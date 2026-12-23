import 'dart:convert';

import 'package:http/http.dart' as http;

import 'format.dart';
import 'models.dart';
import 'store.dart';

/// Курсы валют на дату, ключ не нужен:
/// - гривна — официальный курс НБУ (bank.gov.ua);
/// - остальные — Европейский центробанк через сервис Frankfurter.
final Map<String, double> _cache = {};

/// Сколько основной валюты стоит 1 единица [code] на дату [date].
/// null — курс получить не удалось.
Future<double?> fetchRate(String code, DateTime date) async {
  if (code == baseCur) return 1;
  final today = DateTime.now();
  final day = date.isAfter(today) ? today : date;
  final key = '$code-$baseCur-${dateKey(day)}';
  final cached = _cache[key];
  if (cached != null) return cached;

  double? v;
  if (code == 'UAH' || baseCur == 'UAH') {
    final a = await _uahPer(code, day);
    final b = await _uahPer(baseCur, day);
    if (a != null && b != null && b > 0) v = a / b;
  } else {
    v = await _frankfurter(code, baseCur, day);
  }
  if (v != null && v > 0) _cache[key] = v;
  return v;
}

/// Сколько гривен стоит 1 единица валюты по курсу НБУ.
Future<double?> _uahPer(String code, DateTime day) async {
  if (code == 'UAH') return 1;
  final d = '${day.year}${two(day.month)}${two(day.day)}';
  final u = 'https://bank.gov.ua/NBUStatService/v1/statdirectory/exchange?valcode=$code&date=$d&json';
  try {
    final res = await http.get(Uri.parse(u)).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return null;
    final j = jsonDecode(res.body);
    if (j is List && j.isNotEmpty && j.first is Map) {
      final r = (j.first as Map)['rate'];
      if (r is num && r > 0) return r.toDouble();
    }
  } catch (_) {
    // нет интернета или сервис недоступен
  }
  return null;
}

Future<double?> _frankfurter(String from, String to, DateTime day) async {
  final urls = [
    'https://api.frankfurter.dev/v1/${dateKey(day)}?base=$from&symbols=$to',
    'https://api.frankfurter.app/${dateKey(day)}?from=$from&to=$to',
  ];
  for (final u in urls) {
    try {
      final res = await http.get(Uri.parse(u)).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) continue;
      final j = jsonDecode(res.body);
      final v = (j is Map && j['rates'] is Map) ? (j['rates'] as Map)[to] : null;
      if (v is num && v > 0) return v.toDouble();
    } catch (_) {
      // пробуем следующий адрес
    }
  }
  return null;
}

/// Последний известный курс из уже сохранённых чеков — запасной вариант без интернета.
double? lastKnownRate(String code) {
  if (code == baseCur) return 1;
  DateTime? best;
  double? rate;
  for (final r in store.receipts) {
    if (r.cur != code || r.rate <= 0 || r.rateApprox) continue;
    if (best == null || r.date.isAfter(best)) {
      best = r.date;
      rate = r.rate;
    }
  }
  return rate;
}

/// Примерный курс по заложенным в приложение значениям — последний запасной
/// вариант, чтобы трата не считалась как 0 без интернета.
double approxRate(String code) => approxPerEur(baseCur) / approxPerEur(code);

/// Курс на дату: из интернета, иначе последний известный, иначе примерный.
/// Второе значение — true, если курс примерный.
Future<(double, bool)> rateOrApprox(String code, DateTime date) async {
  if (code == baseCur) return (1.0, false);
  final r = await fetchRate(code, date);
  if (r != null && r > 0) return (r, false);
  final last = lastKnownRate(code);
  if (last != null && last > 0) return (last, true);
  return (approxRate(code), true);
}

/// Как показать курс: "1 zł = 0,2345 €", "1 € = 45,1200 ₴".
String rateText(String symbol, double rate) {
  final s = rate.toStringAsFixed(4).replaceAll('.', ',');
  return '1 $symbol = $s $baseSym';
}

/// Пример курса для подсказки в поле ввода.
String rateHint(String code) {
  final v = approxPerEur(baseCur) / approxPerEur(code);
  return v.toStringAsFixed(4).replaceAll('.', ',');
}

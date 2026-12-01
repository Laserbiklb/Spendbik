import 'dart:convert';

import 'package:http/http.dart' as http;

import 'format.dart';
import 'store.dart';

/// Курс валюты к евро на дату (данные Европейского центробанка через
/// бесплатный сервис Frankfurter, ключ не нужен).
/// Возвращает, сколько евро стоит 1 единица валюты, или null, если
/// получить курс не удалось.
final Map<String, double> _cache = {};

Future<double?> fetchRateToEur(String code, DateTime date) async {
  if (code == 'EUR') return 1;
  final today = DateTime.now();
  final day = date.isAfter(today) ? today : date;
  final key = '$code-${dateKey(day)}';
  final cached = _cache[key];
  if (cached != null) return cached;

  final urls = [
    'https://api.frankfurter.dev/v1/${dateKey(day)}?base=$code&symbols=EUR',
    'https://api.frankfurter.app/${dateKey(day)}?from=$code&to=EUR',
  ];
  for (final u in urls) {
    try {
      final res = await http.get(Uri.parse(u)).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) continue;
      final j = jsonDecode(res.body);
      final v = (j is Map && j['rates'] is Map) ? (j['rates'] as Map)['EUR'] : null;
      if (v is num && v > 0) {
        _cache[key] = v.toDouble();
        return v.toDouble();
      }
    } catch (_) {
      // пробуем следующий адрес
    }
  }
  return null;
}

/// Последний известный курс из уже сохранённых чеков — запасной вариант без интернета.
double? lastKnownRate(String code) {
  if (code == 'EUR') return 1;
  DateTime? best;
  double? rate;
  for (final r in store.receipts) {
    if (r.cur != code || r.rate <= 0) continue;
    if (best == null || r.date.isAfter(best)) {
      best = r.date;
      rate = r.rate;
    }
  }
  return rate;
}

/// Как показать курс: "1 zł = 0,2345 €".
String rateText(String symbol, double rate) {
  final s = rate.toStringAsFixed(4).replaceAll('.', ',');
  return '1 $symbol = $s €';
}

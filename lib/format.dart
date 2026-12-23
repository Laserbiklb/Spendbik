// Вспомогательные функции форматирования и разбора.

import 'i18n.dart';

const List<String> kMonths = [
  'Январь',
  'Февраль',
  'Март',
  'Апрель',
  'Май',
  'Июнь',
  'Июль',
  'Август',
  'Сентябрь',
  'Октябрь',
  'Ноябрь',
  'Декабрь',
];

String monthTitle(DateTime m) => '${tr(kMonths[m.month - 1])} ${m.year}';

String two(int n) => n < 10 ? '0$n' : '$n';

String dateStr(DateTime d) => '${two(d.day)}.${two(d.month)}.${d.year}';

String dateShort(DateTime d) => '${two(d.day)}.${two(d.month)}';

String dateKey(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

DateTime? parseDateKey(String s) {
  final d = DateTime.tryParse(s);
  if (d == null) return null;
  return DateTime(d.year, d.month, d.day);
}

/// 1234.5 -> "1 234,50" (с неразрывным пробелом), отрицательные с минусом.
String money(double v) {
  final neg = v < 0;
  final fixed = v.abs().toStringAsFixed(2);
  final parts = fixed.split('.');
  final intPart = parts[0];
  final buf = StringBuffer();
  for (var i = 0; i < intPart.length; i++) {
    final fromEnd = intPart.length - i;
    buf.write(intPart[i]);
    if (fromEnd > 1 && fromEnd % 3 == 1) buf.write(' ');
  }
  final isZero = fixed == '0.00';
  return '${(neg && !isZero) ? '−' : ''}$buf,${parts[1]}';
}

/// Разбор числа, которое ввёл человек: "1,5", "1.234,56", "−3,20".
double? parseMoney(String s) {
  var t = s.trim();
  t = t.replaceAll(' ', '').replaceAll(' ', '').replaceAll(RegExp(r'€|₴|zł|\$|грн|uah|eur', caseSensitive: false), '');
  t = t.replaceAll('−', '-');
  if (t.isEmpty) return null;
  if (t.contains(',') && t.contains('.')) {
    // формат 1.234,56 — точки это разделители тысяч
    t = t.replaceAll('.', '');
  }
  t = t.replaceAll(',', '.');
  return double.tryParse(t);
}

/// Количество: 3 -> "3", 0.532 -> "0,532".
String qtyStr(double q) {
  if (q == q.roundToDouble()) return q.toInt().toString();
  var s = q.toStringAsFixed(3);
  while (s.endsWith('0')) {
    s = s.substring(0, s.length - 1);
  }
  return s.replaceAll('.', ',');
}

final RegExp _wordChar = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Нормализованное имя для сравнения товаров и магазинов:
/// нижний регистр, только буквы и цифры, одиночные пробелы.
String normName(String s) {
  final lower = s.toLowerCase();
  final buf = StringBuffer();
  var pendingSpace = false;
  for (final r in lower.runes) {
    final ch = String.fromCharCode(r);
    if (_wordChar.hasMatch(ch)) {
      if (pendingSpace && buf.isNotEmpty) buf.write(' ');
      pendingSpace = false;
      buf.write(ch);
    } else {
      pendingSpace = true;
    }
  }
  return buf.toString();
}


/// 615 -> "10:15"
String timeStr(int minutes) => '${two(minutes ~/ 60)}:${two(minutes % 60)}';

/// "10:15" / "10.15" -> 615, иначе null.
int? parseTime(String s) {
  final m = RegExp(r'^\s*(\d{1,2})[:.](\d{2})').firstMatch(s);
  if (m == null) return null;
  final h = int.parse(m.group(1)!);
  final mi = int.parse(m.group(2)!);
  if (h > 23 || mi > 59) return null;
  return h * 60 + mi;
}

const List<String> kWeekdaysShort = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
const List<String> kWeekdaysAcc = [
  'в понедельник',
  'во вторник',
  'в среду',
  'в четверг',
  'в пятницу',
  'в субботу',
  'в воскресенье',
];

/// Первая буква заглавная.
String cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// День на [n] дней позже (раньше при n < 0) — по календарю, без часов:
/// при переходе на летнее/зимнее время в сутках 23 или 25 часов, и
/// «плюс 7 × 24 часа» может попасть не в тот день.
DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

Set<String>? _noNameKeys;

/// Ключ магазина для группировки. Чеки без названия (пустое поле или
/// «Без названия» на любом языке) получают ключ '' — это один «магазин».
String storeKey(String store) {
  final k = normName(store);
  if (k.isEmpty) return '';
  _noNameKeys ??= {for (final s in trAll('Без названия')) normName(s)};
  return _noNameKeys!.contains(k) ? '' : k;
}

/// Название магазина для показа: пустое — «Без названия».
String storeTitle(String store) => storeKey(store).isEmpty ? tr('Без названия') : store.trim();

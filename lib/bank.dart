import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'format.dart';
import 'models.dart';

/// Операция из банковской выписки (только списания, сумма положительная,
/// в основной валюте).
class BankTx {
  final String id;

  /// День покупки. Если в тексте операции есть дата и время покупки
  /// («2026-08-29T18:22»), это они, иначе — день проводки по счёту.
  DateTime date;

  /// Время покупки в минутах от полуночи (null — неизвестно).
  int? minutes;
  double amount;
  final String partner;
  final String purpose;

  /// Код MCC (тип торговой точки) — есть в выписках Монобанка.
  final int? mcc;

  /// Валюта суммы при разборе файла; после [convertTxs] — основная.
  String cur;

  /// new — ждёт проверки, matched — чек уже есть, added — добавлена как трата,
  /// ignored — пропущена.
  String status;
  String? receiptId;

  BankTx({
    required this.id,
    required this.date,
    required this.amount,
    required this.partner,
    required this.purpose,
    this.status = 'new',
    this.receiptId,
    this.mcc,
    this.minutes,
    String? cur,
  }) : cur = cur ?? baseCur;

  /// Имя для траты: получатель, а если его нет — назначение платежа.
  String get title {
    final p = partner.trim();
    if (p.isNotEmpty) return p;
    final r = purpose.trim();
    return r.length > 40 ? '${r.substring(0, 40)}…' : r;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'd': dateKey(date),
        'a': amount,
        'p': partner,
        'r': purpose,
        's': status,
        if (receiptId != null) 'rid': receiptId,
        if (mcc != null) 'mcc': mcc,
        if (minutes != null) 'm': minutes,
      };

  static BankTx? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final d = parseDateKey((raw['d'] ?? '').toString());
    if (d == null) return null;
    return BankTx(
      id: (raw['id'] ?? '').toString(),
      date: d,
      amount: (raw['a'] as num?)?.toDouble() ?? 0,
      partner: (raw['p'] ?? '').toString(),
      purpose: (raw['r'] ?? '').toString(),
      status: (raw['s'] ?? 'new').toString(),
      receiptId: raw['rid'] as String?,
      mcc: (raw['mcc'] as num?)?.toInt(),
      minutes: (raw['m'] as num?)?.toInt(),
    );
  }

  /// Подставляет день и время покупки из текста операции (банк проводит
  /// оплату картой на 1–3 дня позже). Возвращает true, если дата изменилась.
  bool applyPurchaseTime() {
    final pt = purchaseTime(purpose, date);
    if (pt == null) return false;
    final (d, m) = pt;
    final changed = d != date;
    date = d;
    if (m != null) minutes = m;
    return changed;
  }
}

/// День и время покупки из текста операции:
/// Sparkasse — «… 2026-08-29T18:22 Debitk.12 …»,
/// мгновенный перевод — «DATUM 01.08.2026, 20.55 UHR».
/// [booked] — день проводки: покупка не может быть позже него и не раньше чем
/// за 14 дней (иначе это какая-то другая дата в тексте).
(DateTime, int?)? purchaseTime(String purpose, DateTime booked) {
  int? y, mo, d, h, mi;
  var m = RegExp(r'(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})').firstMatch(purpose);
  if (m != null) {
    y = int.parse(m[1]!);
    mo = int.parse(m[2]!);
    d = int.parse(m[3]!);
    h = int.parse(m[4]!);
    mi = int.parse(m[5]!);
  } else {
    m = RegExp(r'DATUM (\d{2})\.(\d{2})\.(\d{4}),? (\d{2})[.:](\d{2}) UHR', caseSensitive: false).firstMatch(purpose);
    if (m == null) return null;
    d = int.parse(m[1]!);
    mo = int.parse(m[2]!);
    y = int.parse(m[3]!);
    h = int.parse(m[4]!);
    mi = int.parse(m[5]!);
  }
  final day = DateTime(y, mo, d);
  if (day.month != mo || day.day != d) return null; // «30.02» и подобное
  final b = DateTime(booked.year, booked.month, booked.day);
  if (day.isAfter(b) || day.isBefore(DateTime(b.year, b.month, b.day - 14))) return null;
  final minutes = h < 24 && mi < 60 ? h * 60 + mi : null;
  return (day, minutes);
}

/// Ключ, по которому одна и та же операция узнаётся в двух выписках за
/// пересекающиеся периоды, даже если банк чуть по-разному записал текст
/// (обрезал хвост, добавил «Teillieferung»): сумма + время покупки из текста,
/// а если его нет — сумма, получатель, день и начало текста до номера карты.
String bankDupKey(BankTx t) {
  final sum = t.amount.toStringAsFixed(2);
  final who = normName(t.partner);
  final m = RegExp(r'\d{4}-\d{2}-\d{2}T\d{2}:\d{2}').firstMatch(t.purpose);
  // время покупки с точностью до минуты + сумма почти никогда не совпадают у
  // разных покупок, а имя получателя банк иногда пишет по-разному («GOOGLE» и
  // «GOOGLE.GOOGLE ONE»), поэтому его тут не учитываем
  if (m != null) return '$sum|${m[0]}';
  var head = t.purpose;
  final k = head.indexOf('Debitk');
  if (k >= 0) head = head.substring(0, k);
  head = normName(head);
  if (head.length > 40) head = head.substring(0, 40);
  return '$sum|$who|${dateKey(t.date)}|$head';
}

// ---------- Разбор CSV ----------

/// Текст файла: UTF-8, а если не получилось — Windows-1251 (кириллица,
/// украинские банки) или Windows-1252 (так выгружает Sparkasse).
String decodeCsv(Uint8List bytes) {
  var b = bytes;
  if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) {
    b = b.sublist(3);
  }
  try {
    return utf8.decode(b);
  } catch (_) {
    final cyr = _cp1251(b);
    final low = cyr.toLowerCase();
    if (low.contains('дата') || low.contains('сума') || low.contains('сумма') || low.contains('опис')) {
      return cyr;
    }
    return latin1.decode(b);
  }
}

const Map<int, int> _cp1251Hi = {
  0x80: 0x0402, 0x81: 0x0403, 0x82: 0x201A, 0x83: 0x0453, 0x84: 0x201E, 0x85: 0x2026,
  0x86: 0x2020, 0x87: 0x2021, 0x88: 0x20AC, 0x89: 0x2030, 0x8A: 0x0409, 0x8B: 0x2039,
  0x8C: 0x040A, 0x8D: 0x040C, 0x8E: 0x040B, 0x8F: 0x040F, 0x90: 0x0452, 0x91: 0x2018,
  0x92: 0x2019, 0x93: 0x201C, 0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014,
  0x99: 0x2122, 0x9A: 0x0459, 0x9B: 0x203A, 0x9C: 0x045A, 0x9D: 0x045C, 0x9E: 0x045B,
  0x9F: 0x045F, 0xA0: 0x00A0, 0xA1: 0x040E, 0xA2: 0x045E, 0xA3: 0x0408, 0xA4: 0x00A4,
  0xA5: 0x0490, 0xA6: 0x00A6, 0xA7: 0x00A7, 0xA8: 0x0401, 0xA9: 0x00A9, 0xAA: 0x0404,
  0xAB: 0x00AB, 0xAC: 0x00AC, 0xAD: 0x00AD, 0xAE: 0x00AE, 0xAF: 0x0407, 0xB0: 0x00B0,
  0xB1: 0x00B1, 0xB2: 0x0406, 0xB3: 0x0456, 0xB4: 0x0491, 0xB5: 0x00B5, 0xB6: 0x00B6,
  0xB7: 0x00B7, 0xB8: 0x0451, 0xB9: 0x2116, 0xBA: 0x0454, 0xBB: 0x00BB, 0xBC: 0x0458,
  0xBD: 0x0405, 0xBE: 0x0455, 0xBF: 0x0457,
};

String _cp1251(List<int> b) {
  final out = StringBuffer();
  for (final x in b) {
    if (x < 0x80) {
      out.writeCharCode(x);
    } else if (x >= 0xC0) {
      out.writeCharCode(0x0410 + x - 0xC0);
    } else {
      out.writeCharCode(_cp1251Hi[x] ?? 0xFFFD);
    }
  }
  return out.toString();
}

List<List<String>> _parseCsv(String text, String sep) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var inQ = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (inQ) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQ = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"') {
      inQ = true;
    } else if (ch == sep) {
      row.add(cell.toString().trim());
      cell.clear();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(cell.toString().trim());
      cell.clear();
      if (row.any((c) => c.isNotEmpty)) rows.add(row);
      row = <String>[];
    } else {
      cell.write(ch);
    }
  }
  row.add(cell.toString().trim());
  if (row.any((c) => c.isNotEmpty)) rows.add(row);
  return rows;
}

String _h(String s) => s
    .toLowerCase()
    // в выписках Монобанка в «Дата i час» бывает латинская i — сводим всё к латинской
    .replaceAll('і', 'i')
    .replaceAll('ї', 'i')
    .replaceAll('\u00a0', ' ')
    .replaceAll('ä', 'ae')
    .replaceAll('ö', 'oe')
    .replaceAll('ü', 'ue')
    .replaceAll('ß', 'ss')
    .trim();

int _find(List<String> header, List<String> rawNames) {
  final h = header.map(_h).toList();
  final names = rawNames.map(_h).toList();
  for (final n in names) {
    final i = h.indexOf(n);
    if (i >= 0) return i;
  }
  for (final n in names) {
    for (var i = 0; i < h.length; i++) {
      if (h[i].contains(n)) return i;
    }
  }
  return -1;
}

DateTime? _date(String s) {
  s = s.trim();
  var m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
  if (m != null) {
    return DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }
  m = RegExp(r'^(\d{1,2})[./](\d{1,2})[./](\d{2,4})').firstMatch(s);
  if (m != null) {
    var y = int.parse(m[3]!);
    if (y < 100) y += 2000;
    return DateTime(y, int.parse(m[2]!), int.parse(m[1]!));
  }
  // дата из Excel — число дней с 30.12.1899
  final n = double.tryParse(s);
  if (n != null && n > 30000 && n < 80000) {
    return DateTime(1899, 12, 30 + n.floor());
  }
  return null;
}

/// Время из ячейки даты («01.09.2026 18:22:05» у Монобанка) в минутах.
int? _time(String s) {
  final m = RegExp(r'\s(\d{1,2}):(\d{2})').firstMatch(s);
  if (m == null) return null;
  final h = int.parse(m[1]!), mi = int.parse(m[2]!);
  return h < 24 && mi < 60 ? h * 60 + mi : null;
}

double? _amount(String s) {
  s = s.replaceAll('−', '-').replaceAll(RegExp(r'[^0-9,.\-+]'), '');
  if (s.isEmpty) return null;
  if (s.contains(',') && s.contains('.')) {
    // 1.234,56 или 1,234.56 — десятичный разделитель тот, что последний
    if (s.lastIndexOf(',') > s.lastIndexOf('.')) {
      s = s.replaceAll('.', '').replaceAll(',', '.');
    } else {
      s = s.replaceAll(',', '');
    }
  } else if (s.contains(',')) {
    s = s.replaceAll(',', '.');
  }
  return double.tryParse(s);
}

/// Результат разбора: операции или текст ошибки.
class CsvResult {
  final List<BankTx> txs;
  final String? error;
  final String bank;
  CsvResult(this.txs, {this.error, this.bank = ''});
}

/// CSV-выписка: N26, Sparkasse (CSV-CAMT), Монобанк, ПриватБанк и похожие.
CsvResult parseBankCsv(String text) {
  final firstLines = text.split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty).take(15);
  var semi = 0, comma = 0;
  for (final l in firstLines) {
    semi += ';'.allMatches(l).length;
    comma += ','.allMatches(l).length;
  }
  final sep = semi > comma ? ';' : ',';
  return parseBankRows(_parseCsv(text, sep));
}

/// Похоже на файл Excel .xlsx (это zip-архив).
bool isXlsx(Uint8List b) => b.length > 4 && b[0] == 0x50 && b[1] == 0x4B && b[2] == 0x03 && b[3] == 0x04;

/// Старый формат Excel .xls — не поддерживается.
bool isOldXls(Uint8List b) => b.length > 4 && b[0] == 0xD0 && b[1] == 0xCF && b[2] == 0x11 && b[3] == 0xE0;

/// Excel-выписка (.xlsx): берём первый лист.
CsvResult parseBankXlsx(Uint8List bytes) {
  try {
    return parseBankRows(readXlsxRows(bytes));
  } catch (_) {
    return CsvResult([], error: 'xlsx');
  }
}

String _xmlText(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'),
        (m) => String.fromCharCode(int.parse(m[2]!, radix: m[1]!.isEmpty ? 10 : 16)))
    .replaceAll('&amp;', '&');

String _joinT(String xml) =>
    RegExp(r'<t[^>]*>([\s\S]*?)</t>').allMatches(xml).map((m) => _xmlText(m[1]!)).join();

int _colIndex(String ref) {
  var n = 0;
  for (final ch in ref.codeUnits) {
    if (ch < 65 || ch > 90) break;
    n = n * 26 + (ch - 64);
  }
  return n - 1;
}

/// Ячейки первого листа .xlsx как таблица строк.
List<List<String>> readXlsxRows(Uint8List bytes) {
  final arc = ZipDecoder().decodeBytes(bytes);
  String? read(String name) {
    final f = arc.findFile(name);
    if (f == null) return null;
    return utf8.decode(f.content as List<int>, allowMalformed: true);
  }

  final shared = <String>[];
  final ss = read('xl/sharedStrings.xml');
  if (ss != null) {
    for (final m in RegExp(r'<si>([\s\S]*?)</si>').allMatches(ss)) {
      shared.add(_joinT(m[1]!));
    }
  }
  var sheetName = 'xl/worksheets/sheet1.xml';
  if (arc.findFile(sheetName) == null) {
    final any = arc.files.where((f) => f.name.startsWith('xl/worksheets/sheet') && f.name.endsWith('.xml')).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    if (any.isEmpty) throw const FormatException('no sheet');
    sheetName = any.first.name;
  }
  final sheet = read(sheetName)!;
  final rows = <List<String>>[];
  for (final rm in RegExp(r'<row[^>]*>([\s\S]*?)</row>').allMatches(sheet)) {
    final row = <String>[];
    for (final cm in RegExp(r'<c\b([^>]*?)(?:/>|>([\s\S]*?)</c>)').allMatches(rm[1]!)) {
      final attrs = cm[1]!;
      final inner = cm[2] ?? '';
      final ref = RegExp(r'\br="([A-Z]+)\d+"').firstMatch(attrs)?[1];
      final type = RegExp(r'\bt="(\w+)"').firstMatch(attrs)?[1] ?? '';
      final v = RegExp(r'<v>([\s\S]*?)</v>').firstMatch(inner)?[1];
      String text;
      if (type == 's' && v != null) {
        final i = int.tryParse(v) ?? -1;
        text = i >= 0 && i < shared.length ? shared[i] : '';
      } else if (type == 'inlineStr') {
        text = _joinT(inner);
      } else {
        text = v == null ? '' : _xmlText(v);
      }
      final col = ref == null ? row.length : _colIndex(ref);
      while (row.length < col) {
        row.add('');
      }
      if (col < row.length) {
        row[col] = text.trim();
      } else {
        row.add(text.trim());
      }
    }
    if (row.any((c) => c.isNotEmpty)) rows.add(row);
  }
  return rows;
}

/// Выписка как таблица строк (из CSV или Excel). Берёт только списания.
CsvResult parseBankRows(List<List<String>> rows) {
  if (rows.length < 2) return CsvResult([], error: 'empty');

  // Строка заголовка — первая, где есть столбец с датой и суммой.
  var hi = -1;
  for (var i = 0; i < rows.length && i < 25; i++) {
    final h = rows[i].map(_h).toList();
    final hasDate = h.any((x) =>
        x.contains('date') || x.contains('datum') || x.contains('buchungstag') || x.contains('дата'));
    final hasAmount = h.any((x) =>
        x.contains('amount') || x.contains('betrag') || x.contains('сума') || x.contains('сумма'));
    if (hasDate && hasAmount) {
      hi = i;
      break;
    }
  }
  if (hi < 0) return CsvResult([], error: 'format');
  final header = rows[hi];
  final hl = header.map(_h).join(' ');
  final bank = hl.contains('mcc') && hl.contains('детал')
      ? 'Монобанк'
      : (hl.contains('опис операц') || hl.contains('описание операц'))
          ? 'ПриватБанк'
          : hl.contains('auftragskonto') || hl.contains('buchungstag')
              ? 'Sparkasse'
              : (hl.contains('partner name') || hl.contains('payee') ? 'N26' : '');
  final ukr = bank == 'Монобанк' || bank == 'ПриватБанк' || hl.contains('сума') || hl.contains('сумма');

  final iDate = _find(header, [
    'booking date', 'buchungstag', 'дата і час операції', 'дата операції', 'дата операции',
    'date', 'datum', 'valutadatum', 'value date', 'дата',
  ]);
  final iAmount = _find(header, [
    'amount (eur)', 'betrag (eur)',
    'сума в валюті картки', 'сумма в валюте карты', 'сума в валюті рахунку', 'сумма в валюте счета',
    'betrag', 'amount', 'сума', 'сумма',
  ]);
  final iPartner = _find(header, [
    'partner name',
    'payee',
    'beguenstigter/zahlungspflichtiger',
    'name zahlungsbeteiligter',
    'zahlungsempfaenger',
    'empfaenger',
    'auftraggeber',
    'деталі операції',
    'опис операції',
    'описание операции',
    'детали операции',
    'опис',
    'описание',
    'контрагент',
    'name',
  ]);
  final iPurpose = _find(header, [
    'payment reference', 'verwendungszweck', 'reference', 'buchungstext',
    'призначення платежу', 'назначение платежа', 'категорія', 'категория',
  ]);
  final iMcc = _find(header, ['mcc']);
  // Валюта суммы: «Сума в валюті картки (UAH)» или отдельный столбец валюты картки.
  var fileCur = '';
  if (iAmount >= 0) {
    final m = RegExp(r'\(([a-zA-Z]{3})\)').firstMatch(header[iAmount]);
    if (m != null) fileCur = m[1]!.toUpperCase();
  }
  // Если валюта уже указана в заголовке суммы («Amount (EUR)»), отдельный столбец
  // не смотрим: у N26 «Original Currency» — это валюта покупки, а не суммы.
  var iCur = fileCur.isNotEmpty
      ? -1
      : _find(header, ['валюта картки', 'валюта карты', 'валюта рахунку', 'валюта счета', 'waehrung', 'currency']);
  if (iCur >= 0 && _h(header[iCur]).contains('original')) iCur = -1;
  if (iDate < 0 || iAmount < 0) return CsvResult([], error: 'format');
  final defaultCur = fileCur.isNotEmpty ? fileCur : (ukr ? 'UAH' : 'EUR');

  final out = <BankTx>[];
  final seen = <String, int>{};
  for (var r = hi + 1; r < rows.length; r++) {
    final row = rows[r];
    String col(int i) => i >= 0 && i < row.length ? row[i] : '';
    final d = _date(col(iDate));
    final a = _amount(col(iAmount));
    if (d == null || a == null) continue;
    if (a >= 0) continue; // только списания
    var cur = col(iCur).toUpperCase().trim();
    if (cur == 'ГРН' || cur == '₴') cur = 'UAH';
    if (cur.isEmpty || iCur < 0) cur = defaultCur;
    if (!kCurrencies.any((c) => c.code == cur)) continue;
    final partner = col(iPartner).replaceAll(RegExp(r'\s+'), ' ').trim();
    final purpose = iPurpose == iPartner ? '' : col(iPurpose).replaceAll(RegExp(r'\s+'), ' ').trim();
    final base = '${dateKey(d)}|${(-a).toStringAsFixed(2)}|${normName(partner)}|${normName(purpose)}';
    final n = (seen[base] ?? 0) + 1;
    seen[base] = n;
    // id — по дню проводки (как в прошлых версиях), а дата траты — день покупки
    final t = BankTx(
      id: 'tx-${stableHash(base)}-$n',
      date: d,
      amount: -a,
      partner: partner,
      purpose: purpose,
      mcc: int.tryParse(col(iMcc)),
      minutes: _time(col(iDate)),
      cur: cur,
    );
    t.applyPurchaseTime();
    out.add(t);
  }
  return CsvResult(out, bank: bank);
}

/// Переводит суммы операций в основную валюту по курсу на дату.
/// Возвращает операции, для которых курс нашёлся.
Future<List<BankTx>> convertTxs(
  List<BankTx> txs,
  Future<double?> Function(String cur, DateTime date) rate,
) async {
  final out = <BankTx>[];
  for (final t in txs) {
    if (t.cur == baseCur) {
      out.add(t);
      continue;
    }
    final r = await rate(t.cur, t.date);
    if (r == null || r <= 0) continue;
    t.amount = double.parse((t.amount * r).toStringAsFixed(2));
    t.cur = baseCur;
    out.add(t);
  }
  return out;
}

// ---------- Сопоставление с чеками ----------

/// Для новых операций ищет чек с той же суммой (±1 цент) в пределах ±2 дней.
/// [all] — все операции из всех выписок: чек, к которому уже привязана любая
/// из них, второй раз не используется (иначе новая покупка той же цены
/// «пряталась» бы за старым чеком). Возвращает, сколько операций нашли чек.
int matchTransactions(List<BankTx> txs, List<Receipt> receipts, {List<BankTx>? all}) {
  final used = <String>{
    for (final t in all ?? txs)
      if (t.receiptId != null) t.receiptId!,
    for (final t in txs)
      if (t.receiptId != null) t.receiptId!,
  };
  var matched = 0;
  for (final t in txs) {
    if (t.status != 'new') continue;
    Receipt? best;
    var bestGap = 99;
    for (final r in receipts) {
      if (used.contains(r.id)) continue;
      if ((r.totalBase - t.amount).abs() > 0.011) continue;
      final gap = r.date.difference(t.date).inDays.abs();
      if (gap > 2 || gap >= bestGap) continue;
      best = r;
      bestGap = gap;
    }
    if (best != null) {
      t.status = 'matched';
      t.receiptId = best.id;
      used.add(best.id);
      matched++;
    }
  }
  return matched;
}

/// Категория по коду MCC (тип торговой точки из выписки Монобанка).
String? _catByMcc(int mcc) {
  if (mcc == 5411 || mcc == 5422 || mcc == 5441 || mcc == 5451 || mcc == 5462 || mcc == 5499) return 'food_other';
  if (mcc == 5812) return 'eat_rest';
  if (mcc == 5813) return 'eat_bar';
  if (mcc == 5814) return 'eat_fast';
  if (mcc == 5912) return 'hl_meds';
  if (mcc == 5977) return 'hl_cosmetics';
  if (mcc == 7230 || mcc == 7298) return 'hl_barber';
  if (mcc >= 8011 && mcc <= 8099) return 'hl_doctor';
  if (mcc == 8043) return 'hl_optics';
  if (mcc == 5541 || mcc == 5542 || mcc == 5983) return 'tr_fuel';
  if (mcc == 4121) return 'tr_taxi';
  if (mcc == 4111 || mcc == 4131) return 'tr_public';
  if (mcc == 4112) return 'tr_train';
  if (mcc == 4511 || (mcc >= 3000 && mcc <= 3299)) return 'tr_flight';
  if (mcc == 7523) return 'tr_parking';
  if (mcc == 7512 || mcc == 7519) return 'tr_rent';
  if (mcc == 7531 || mcc == 7538 || mcc == 7542 || mcc == 5533) return 'tr_car';
  if (mcc == 7011 || (mcc >= 3501 && mcc <= 3999) || mcc == 4722) return 'fun_travel';
  if (mcc == 4814) return 'tech_phone';
  if (mcc == 4899) return 'tech_internet';
  if (mcc == 4900) return 'hs_utils';
  if (mcc == 5732 || mcc == 5734 || mcc == 5045 || mcc == 5946) return 'tech_devices';
  if (mcc == 5815 || mcc == 5817 || mcc == 5818) return 'fun_streaming';
  if (mcc == 5816) return 'fun_games';
  if (mcc == 7832 || mcc == 7922) return 'fun_cinema';
  if (mcc == 7991 || mcc == 7996 || mcc == 7999) return 'fun_events';
  if (mcc == 7941 || mcc == 7997 || mcc == 5941 || mcc == 5655) return 'fun_sport';
  if (mcc == 5942 || mcc == 5994) return 'fun_books';
  if (mcc == 5945) return 'fun_toys';
  if (mcc == 5651 || mcc == 5691 || mcc == 5699 || mcc == 5611 || mcc == 5621 || mcc == 5631 || mcc == 5641) return 'cl_clothes';
  if (mcc == 5661) return 'cl_shoes';
  if (mcc == 5200 || mcc == 5211 || mcc == 5251 || mcc == 5231) return 'home_tools';
  if (mcc == 5712 || mcc == 5714 || mcc == 5719) return 'home_furniture';
  if (mcc == 5992 || mcc == 5947) return 'oth_gifts';
  if (mcc == 5995 || mcc == 742) return 'home_pets';
  if (mcc == 5193 || mcc == 5261) return 'home_plants';
  if (mcc == 8220 || mcc == 8299 || mcc == 8211) return 'oth_edu';
  if (mcc == 8398) return 'oth_charity';
  if (mcc == 9311 || mcc == 9399 || mcc == 9222) return 'oth_fees';
  if (mcc == 6300) return 'hs_insurance';
  if (mcc == 6011 || mcc == 6010 || mcc == 4829 || mcc == 6012 || mcc == 6538) return 'oth_cash';
  if (mcc == 4215) return 'oth_post';
  return null;
}

/// Простые подсказки категории по названию получателя (если Gemini не спрашивали).
String guessCategory(String text, {int? mcc}) {
  final s = normName(text);
  final padded = ' $s ';
  // короткие слова (atb, eva, wog…) — только с начала слова, чтобы не ловить их внутри других
  bool has(List<String> w) => w.any((x) => x.length <= 4 ? padded.contains(' $x') : s.contains(x));
  // Украинские магазины и сервисы (в выписках пишутся и кириллицей, и латиницей)
  if (has(['atb', 'атб', 'silpo', 'сільпо', 'novus', 'новус', 'fora', 'фора', 'varus', 'варус', 'auchan', 'ашан',
    'metro cash', 'eko market', 'еко маркет', 'velmart', 'велмарт', 'tavria', 'таврія', 'rukavychka', 'рукавичка',
    'kopiyka', 'копійка', 'thrash', 'траш', 'blyzenko', 'близенько', 'nash kraj', 'наш край'])) {
    return 'food_other';
  }
  if (has(['eva', 'єва', 'watsons', 'prostor', 'простор'])) return 'hl_hygiene';
  if (has(['apteka', 'аптека', 'podorozhnyk', 'подорожник', 'анц', 'pharmacy'])) return 'hl_meds';
  if (has(['glovo', 'bolt food', 'rocket'])) return 'eat_delivery';
  if (has(['uklon', 'уклон', 'bolt'])) return 'tr_taxi';
  if (has(['okko', 'окко', 'wog', 'socar', 'ukrnafta', 'укрнафта', 'brsm', 'брсм'])) return 'tr_fuel';
  if (has(['uz gov', 'укрзалізниця', 'ukrzaliznytsia', 'busfor'])) return 'tr_train';
  if (has(['kyivstar', 'київстар', 'lifecell', 'vodafone ua'])) return 'tech_phone';
  if (has(['nova poshta', 'нова пошта', 'novaposhta', 'ukrposhta', 'укрпошта', 'meest'])) return 'oth_post';
  if (has(['rozetka', 'розетка', 'prom ua', 'olx'])) return 'oth_other';
  if (has(['comfy', 'комфі', 'foxtrot', 'фокстрот', 'allo', 'алло', 'moyo'])) return 'tech_devices';
  if (has(['yasno', 'ясно', 'dtek', 'дтек', 'oblenergo', 'обленерго'])) return 'hs_power';
  if (has(['naftogaz', 'нафтогаз', 'osbb', 'осбб', 'vodokanal', 'водоканал', 'комунал'])) return 'hs_utils';
  if (has(['povernys zhyvym', 'повернись живим', 'prytula', 'притула', 'united24', 'зсу', 'донат', 'на збір'])) return 'oth_charity';
  if (has(['megogo', 'sweet tv', 'kyivstar tv'])) return 'fun_streaming';
  if (has(['multiplex', 'мультиплекс', 'planeta kino', 'планета кіно'])) return 'fun_cinema';
  if (has(['puzata khata', 'пузата хата', 'lvivski kruasany', 'львівські круасани'])) return 'eat_rest';
  if (has(['aroma kava', 'starbucks', 'кава'])) return 'eat_coffee';
  if (has(['зняття готівки', 'банкомат', 'atm', 'переказ', 'p2p'])) return 'oth_cash';
  // Немецкие и польские
  if (has(['aldi', 'lidl', 'rewe', 'edeka', 'netto', 'penny', 'kaufland', 'norma', 'biedronka', 'zabka'])) return 'food_other';
  if (has(['dm drogerie', 'dm-drogerie', 'rossmann', 'mueller', 'müller'])) return 'hl_hygiene';
  if (has(['apotheke'])) return 'hl_meds';
  if (has(['spotify', 'netflix', 'disney', 'youtube', 'prime video', 'dazn'])) return 'fun_streaming';
  if (has(['steam', 'playstation', 'xbox', 'nintendo'])) return 'fun_games';
  if (has(['lieferando', 'wolt', 'uber eats'])) return 'eat_delivery';
  if (has(['mcdonald', 'burger king', 'kfc'])) return 'eat_fast';
  if (has(['deutsche bahn', 'db vertrieb', 'flixbus', 'flixtrain', 'metronom'])) return 'tr_train';
  if (has(['hvv', 'deutschlandticket', 'kvg', 'stadtwerke verkehr'])) return 'tr_public';
  if (has(['shell', 'aral', 'esso', 'jet ', 'total'])) return 'tr_fuel';
  if (has(['vodafone', 'telekom', 'o2 ', 'telefonica', 'aldi talk', 'congstar', 'fraenk'])) return 'tech_phone';
  if (has(['amazon', 'temu', 'otto', 'ebay'])) return 'oth_other';
  if (has(['zalando', 'h&m', 'primark', 'deichmann', 'c&a'])) return 'cl_clothes';
  if (has(['ikea', 'obi', 'hornbach', 'bauhaus', 'epicentr', 'епіцентр'])) return 'home_furniture';
  if (has(['miete', 'vermiet', 'wohnungs', 'оренда'])) return 'hs_rent';
  if (has(['strom', 'energie', 'stadtwerke'])) return 'hs_power';
  if (has(['versicherung', 'allianz', 'huk', 'techniker krankenkasse', 'aok', 'страхування'])) return 'hs_insurance';
  if (has(['rundfunk', 'beitragsservice'])) return 'hs_tv';
  if (mcc != null) {
    final c = _catByMcc(mcc);
    if (c != null) return c;
  }
  if (has(['paypal'])) return 'oth_other';
  return 'oth_other';
}

// ---------- Поиск подписок ----------

class SubscriptionHint {
  final String key;
  final String name;
  final double amount;
  final String cat;
  final int day;
  final DateTime lastDate;
  final int months;
  SubscriptionHint(this.key, this.name, this.amount, this.cat, this.day, this.lastDate, this.months);
}

/// Ищет одинаковые суммы у одного получателя минимум в 3 разных месяцах подряд
/// (с промежутками 25–35 дней). Учитывает и чеки, и операции из выписки.
List<SubscriptionHint> findSubscriptions(
  List<Receipt> receipts,
  List<Recurring> recurring,
  Set<String> dismissed,
) {
  final known = {for (final r in recurring) normName(r.name)};
  // (получатель, сумма) -> даты
  final groups = <String, List<Receipt>>{};
  for (final r in receipts) {
    if (r.source == 'recurring') continue;
    final k = normName(r.store);
    if (k.isEmpty) continue;
    final amount = r.totalBase;
    if (amount <= 0) continue;
    final gk = '$k|${amount.toStringAsFixed(2)}';
    groups.putIfAbsent(gk, () => []).add(r);
  }
  final out = <SubscriptionHint>[];
  groups.forEach((gk, list) {
    final k = gk.split('|').first;
    if (known.contains(k) || dismissed.contains(k)) return;
    list.sort((a, b) => a.date.compareTo(b.date));
    // самая длинная цепочка «примерно раз в месяц», заканчивающаяся последней оплатой
    var chain = 1;
    for (var i = list.length - 1; i > 0; i--) {
      final gap = list[i].date.difference(list[i - 1].date).inDays;
      if (gap >= 25 && gap <= 35) {
        chain++;
      } else if (gap < 25) {
        continue; // повтор в том же месяце — не подписка, но и не обрыв
      } else {
        break;
      }
    }
    if (chain < 3) return;
    final last = list.last;
    // давно не платили (больше 45 дней) — подписка, видимо, закончилась
    if (DateTime.now().difference(last.date).inDays > 45) return;
    final cat = last.items.isNotEmpty ? last.items.first.cat : 'oth_other';
    out.add(SubscriptionHint(k, last.store, last.totalBase, cat, last.date.day, last.date, chain));
  });
  out.sort((a, b) => b.amount.compareTo(a.amount));
  return out;
}

/// Операции из PDF-выписки (их прочитал Gemini) → списания для импорта.
List<BankTx> txsFromStatement(List<(DateTime, double, String, String, String)> lines) {
  final out = <BankTx>[];
  final seen = <String, int>{};
  for (final (d, a, partner, purpose, cur) in lines) {
    if (a >= 0) continue;
    final c = kCurrencies.any((x) => x.code == cur) ? cur : baseCur;
    // Gemini может по-разному пересказать получателя и текст при повторном
    // чтении той же выписки, поэтому id — только из дня, суммы, валюты и номера
    // такой операции за день.
    final base = '${dateKey(d)}|${(-a).toStringAsFixed(2)}|$c';
    final n = (seen[base] ?? 0) + 1;
    seen[base] = n;
    final t = BankTx(
      id: 'pdf-${stableHash(base)}-$n',
      date: d,
      amount: -a,
      partner: partner,
      purpose: purpose,
      cur: c,
    );
    t.applyPurchaseTime();
    out.add(t);
  }
  return out;
}

/// Стабильный хеш строки (FNV-1a), чтобы id операций не менялись между версиями.
String stableHash(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h.toRadixString(36);
}

import 'dart:convert';
import 'dart:typed_data';

import 'format.dart';
import 'models.dart';

/// Операция из банковской выписки (только списания, сумма положительная, в евро).
class BankTx {
  final String id;
  final DateTime date;
  final double amount;
  final String partner;
  final String purpose;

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
  });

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
    );
  }
}

// ---------- Разбор CSV ----------

/// Текст файла: UTF-8, а если не получилось — Windows-1252 (так выгружает Sparkasse).
String decodeCsv(Uint8List bytes) {
  var b = bytes;
  if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) {
    b = b.sublist(3);
  }
  try {
    return utf8.decode(b);
  } catch (_) {
    return latin1.decode(b);
  }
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
    .replaceAll('ä', 'ae')
    .replaceAll('ö', 'oe')
    .replaceAll('ü', 'ue')
    .replaceAll('ß', 'ss')
    .trim();

int _find(List<String> header, List<String> names) {
  final h = header.map(_h).toList();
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
  m = RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{2,4})').firstMatch(s);
  if (m != null) {
    var y = int.parse(m[3]!);
    if (y < 100) y += 2000;
    return DateTime(y, int.parse(m[2]!), int.parse(m[1]!));
  }
  return null;
}

double? _amount(String s) {
  s = s.replaceAll(RegExp(r'[^0-9,.\-+]'), '');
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

/// Понимает выписки N26 и Sparkasse (CSV-CAMT), а также похожие форматы
/// других немецких банков. Берёт только списания.
CsvResult parseBankCsv(String text) {
  final firstLine = text.split(RegExp(r'\r?\n')).firstWhere(
        (l) => l.trim().isNotEmpty,
        orElse: () => '',
      );
  final sep = ';'.allMatches(firstLine).length > ','.allMatches(firstLine).length ? ';' : ',';
  final rows = _parseCsv(text, sep);
  if (rows.length < 2) return CsvResult([], error: 'empty');

  // Строка заголовка — первая, где есть столбец с датой и суммой.
  var hi = -1;
  for (var i = 0; i < rows.length && i < 15; i++) {
    final h = rows[i].map(_h).toList();
    final hasDate = h.any((x) => x.contains('date') || x.contains('datum') || x.contains('buchungstag'));
    final hasAmount = h.any((x) => x.contains('amount') || x.contains('betrag'));
    if (hasDate && hasAmount) {
      hi = i;
      break;
    }
  }
  if (hi < 0) return CsvResult([], error: 'format');
  final header = rows[hi];
  final hl = header.map(_h).join(' ');
  final bank = hl.contains('auftragskonto') || hl.contains('buchungstag')
      ? 'Sparkasse'
      : (hl.contains('partner name') || hl.contains('payee') ? 'N26' : '');

  final iDate = _find(header, ['booking date', 'buchungstag', 'date', 'datum', 'valutadatum', 'value date']);
  final iAmount = _find(header, ['amount (eur)', 'betrag (eur)', 'betrag', 'amount']);
  final iPartner = _find(header, [
    'partner name',
    'payee',
    'beguenstigter/zahlungspflichtiger',
    'name zahlungsbeteiligter',
    'zahlungsempfaenger',
    'empfaenger',
    'auftraggeber',
    'name',
  ]);
  final iPurpose = _find(header, ['payment reference', 'verwendungszweck', 'reference', 'buchungstext']);
  final iCur = _find(header, ['waehrung', 'currency']);
  if (iDate < 0 || iAmount < 0) return CsvResult([], error: 'format');

  final out = <BankTx>[];
  final seen = <String, int>{};
  for (var r = hi + 1; r < rows.length; r++) {
    final row = rows[r];
    String col(int i) => i >= 0 && i < row.length ? row[i] : '';
    final d = _date(col(iDate));
    final a = _amount(col(iAmount));
    if (d == null || a == null) continue;
    if (a >= 0) continue; // только списания
    final cur = col(iCur).toUpperCase();
    if (cur.isNotEmpty && cur != 'EUR') continue;
    final partner = col(iPartner).replaceAll(RegExp(r'\s+'), ' ').trim();
    final purpose = col(iPurpose).replaceAll(RegExp(r'\s+'), ' ').trim();
    final base = '${dateKey(d)}|${(-a).toStringAsFixed(2)}|${normName(partner)}|${normName(purpose)}';
    final n = (seen[base] ?? 0) + 1;
    seen[base] = n;
    out.add(BankTx(
      id: 'tx-${stableHash(base)}-$n',
      date: d,
      amount: -a,
      partner: partner,
      purpose: purpose,
    ));
  }
  return CsvResult(out, bank: bank);
}

// ---------- Сопоставление с чеками ----------

/// Для новых операций ищет чек с той же суммой (±1 цент) в пределах ±2 дней.
/// Возвращает, сколько операций нашли свой чек.
int matchTransactions(List<BankTx> txs, List<Receipt> receipts) {
  final used = <String>{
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
      if ((r.totalEur - t.amount).abs() > 0.011) continue;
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

/// Простые подсказки категории по названию получателя (если Gemini не спрашивали).
String guessCategory(String text) {
  final s = normName(text);
  bool has(List<String> w) => w.any((x) => s.contains(x));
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
  if (has(['ikea', 'obi', 'hornbach', 'bauhaus'])) return 'home_furniture';
  if (has(['miete', 'vermiet', 'wohnungs'])) return 'hs_rent';
  if (has(['strom', 'energie', 'stadtwerke'])) return 'hs_power';
  if (has(['versicherung', 'allianz', 'huk', 'techniker krankenkasse', 'aok'])) return 'hs_insurance';
  if (has(['rundfunk', 'beitragsservice'])) return 'hs_tv';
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
    final amount = r.totalEur;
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
    out.add(SubscriptionHint(k, last.store, last.totalEur, cat, last.date.day, last.date, chain));
  });
  out.sort((a, b) => b.amount.compareTo(a.amount));
  return out;
}

/// Операции из PDF-выписки (их прочитал Gemini) → списания для импорта.
List<BankTx> txsFromStatement(List<(DateTime, double, String, String)> lines) {
  final out = <BankTx>[];
  final seen = <String, int>{};
  for (final (d, a, partner, purpose) in lines) {
    if (a >= 0) continue;
    final base = '${dateKey(d)}|${(-a).toStringAsFixed(2)}|${normName(partner)}|${normName(purpose)}';
    final n = (seen[base] ?? 0) + 1;
    seen[base] = n;
    out.add(BankTx(
      id: 'tx-${stableHash(base)}-$n',
      date: d,
      amount: -a,
      partner: partner,
      purpose: purpose,
    ));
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

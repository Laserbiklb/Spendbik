import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'format.dart';
import 'models.dart';
import 'i18n.dart';

/// Вид ошибки: от него зависит, ждать ли всей очереди или перейти к следующему чеку.
enum GeminiError {
  /// Нет интернета — ждать будут все чеки.
  network,

  /// Лимит запросов — ждать будут все чеки.
  rateLimit,

  /// Gemini не успел ответить — возможно, дело в самом файле.
  timeout,

  /// Перегрузка серверов Google.
  server,

  /// Постоянная ошибка (ключ, модель, фильтр, слишком длинный файл…).
  other,
}

class GeminiException implements Exception {
  final String message;
  final GeminiError kind;

  GeminiException(this.message, {this.kind = GeminiError.other});

  /// Временная проблема (нет сети, лимит, перегрузка, таймаут) — можно повторить позже.
  bool get retry => kind != GeminiError.other;

  /// Проблема не в конкретном файле — остальные чеки очереди тоже не пройдут.
  bool get blocksQueue => kind == GeminiError.network || kind == GeminiError.rateLimit;

  @override
  String toString() => message;
}

String _cleanModel(String model) {
  final m = model.trim().replaceFirst(RegExp(r'^models/'), '');
  return m.isEmpty ? 'gemini-3.1-flash-lite' : m;
}

/// Отправляет запрос в Gemini и возвращает текст ответа (JSON).
/// Общая логика для чеков, выписок и категорий: повтор без настройки
/// «размышлений», если модель её не знает; до 3 попыток при перегрузке
/// серверов; понятные ошибки при обрыве ответа и фильтрах.
Future<String> _generate({
  required String apiKey,
  required String model,
  required Map<String, dynamic> body,
  required Duration timeout,
  void Function(String)? onStatus,
}) async {
  model = _cleanModel(model);
  final uri = Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent');
  late http.Response res;
  const maxAttempts = 3;
  for (var attempt = 1; attempt <= maxAttempts; attempt++) {
    if (attempt > 1) onStatus?.call(tr('Gemini перегружен, попытка {0} из {1}…', [attempt, maxAttempts]));
    try {
      res = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json', 'x-goog-api-key': apiKey},
            body: jsonEncode(body),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw GeminiException(
          tr('Gemini не ответил за {0} с. Попробуйте ещё раз или смените модель в настройках (например, gemini-flash-latest).',
              [timeout.inSeconds]),
          kind: GeminiError.timeout);
    } on SocketException {
      throw GeminiException(tr('Нет подключения к интернету.'), kind: GeminiError.network);
    } on http.ClientException {
      throw GeminiException(tr('Нет подключения к интернету или сервер недоступен.'), kind: GeminiError.network);
    } catch (e) {
      throw GeminiException(tr('Не удалось связаться с Gemini: {0}', [e]), kind: GeminiError.network);
    }
    // Модель не знает настройку thinkingLevel — повторяем без неё (не считая попытку)
    final gc = body['generationConfig'];
    if (res.statusCode == 400 &&
        gc is Map &&
        gc.containsKey('thinkingConfig') &&
        utf8.decode(res.bodyBytes, allowMalformed: true).toLowerCase().contains('think')) {
      gc.remove('thinkingConfig');
      attempt--;
      continue;
    }
    // 500/503 — временная перегрузка Google: короткая пауза и повтор
    if ((res.statusCode == 503 || res.statusCode == 500) && attempt < maxAttempts) {
      await Future.delayed(Duration(seconds: 3 * attempt));
      continue;
    }
    break;
  }

  if (res.statusCode != 200) {
    throw GeminiException(
      _apiError(res, model),
      kind: res.statusCode == 429
          ? GeminiError.rateLimit
          : res.statusCode >= 500
              ? GeminiError.server
              : GeminiError.other,
    );
  }

  dynamic j;
  try {
    j = jsonDecode(utf8.decode(res.bodyBytes));
  } catch (_) {
    throw GeminiException(tr('Gemini вернул непонятный ответ.'));
  }
  final cands = j is Map ? j['candidates'] : null;
  if (cands is! List || cands.isEmpty || cands[0] is! Map) {
    throw GeminiException(
        tr('Gemini не вернул результат (возможно, фото отклонено фильтром). Попробуйте другое фото.'));
  }
  final cand = cands[0] as Map;
  final content = cand['content'];
  final parts = content is Map ? content['parts'] : null;
  var text = '';
  if (parts is List) {
    for (final p in parts) {
      // «мысли» модели (thought: true) в ответ не входят
      if (p is Map && p['text'] is String && p['thought'] != true) text += p['text'] as String;
    }
  }
  final finish = (cand['finishReason'] ?? '').toString();
  if (finish == 'MAX_TOKENS') {
    throw GeminiException(tr(
        'Ответ Gemini оборвался: документ слишком длинный для одного запроса. Снимите чек частями, разделите PDF или смените модель в настройках.'));
  }
  text = text.trim();
  if (text.isEmpty &&
      const {'SAFETY', 'PROHIBITED_CONTENT', 'RECITATION', 'BLOCKLIST', 'SPII', 'OTHER', 'IMAGE_SAFETY'}
          .contains(finish)) {
    throw GeminiException(
        tr('Gemini не вернул результат (возможно, фото отклонено фильтром). Попробуйте другое фото.'));
  }
  if (text.startsWith('```')) {
    final i = text.indexOf('\n');
    final k = text.lastIndexOf('```');
    if (i >= 0 && k > i) text = text.substring(i + 1, k).trim();
  }
  return text;
}

/// Разбирает JSON-ответ или бросает понятную ошибку.
Map _decodeObject(String text) {
  dynamic data;
  try {
    data = jsonDecode(text);
  } catch (_) {
    throw GeminiException(tr('Не удалось разобрать ответ Gemini. Попробуйте ещё раз.'));
  }
  if (data is! Map) throw GeminiException(tr('Не удалось разобрать ответ Gemini. Попробуйте ещё раз.'));
  return data;
}

class ScanResult {
  final String store;
  final DateTime? date;
  final double? total;
  final List<Item> items;
  final String currency;
  final int? minutes;
  ScanResult(this.store, this.date, this.total, this.items, this.currency,
      this.minutes);
}

String _buildPrompt() => '''
You read photos of shop receipts from Germany (Lidl, Rewe, Aldi, Edeka, Kaufland, Netto, Penny, dm, Rossmann, bakeries, cafes, fuel stations), Ukraine (АТБ, Сільпо, Novus, Фора, Varus, Ашан, METRO, ЕКО маркет, Велмарт, Таврія В, Рукавичка, Копійка, Thrash!, Близенько, EVA, Watsons, Prostor, аптеки АНЦ / Подорожник / 911, OKKO, WOG, SOCAR, Comfy, Фокстрот, Rozetka, Нова Пошта, cafes and restaurants) and Poland (Biedronka, Lidl, Żabka, Carrefour, Auchan, Kaufland, Rossmann, Orlen). Extract the data and return JSON only.

Fields:
- store: short shop name, for example "Lidl", "Rewe", "АТБ" or "Сільпо". Write Ukrainian shop names as the shop itself writes them, without the legal form (ТОВ, ФОП, ПП).
- date: purchase date as YYYY-MM-DD (convert DD.MM.YY or DD.MM.YYYY). Today is ${dateKey(DateTime.now())}: a two-digit year means 20YY, e.g. "${_example().$1}" is ${_example().$2}; receipts are almost always from the last few weeks, never from the future. Empty string if not visible.
- time: purchase time as HH:MM in 24-hour format (usually printed next to the date, e.g. "17:17 Uhr"). Empty string if not visible.
- currency: currency of the receipt: EUR, UAH, PLN or USD. Ukrainian receipts (грн, ₴, UAH, "ФІСКАЛЬНИЙ ЧЕК", ПДВ, "СУМА") are UAH. Polish receipts (zł, PLN, "SUMA PLN", "PARAGON FISKALNY", PTU) are PLN. If the currency is not visible, use ${baseCur}.
- total: final amount paid as a number, in the receipt currency.
- items: every purchased line, each with:
  - name: product name as printed, with obvious OCR mistakes fixed. Keep the original language.
  - quantity: number of pieces or weight in kg. Use 1 if unknown.
  - total: price of the whole line in the receipt currency as a number (quantity already included). Negative for discounts and returned deposits.
  - amount and amountUnit: total weight or volume of the whole line, so the price per kg or litre can be compared. amountUnit is "kg" or "l". Examples: "BUTTER 250G" ×1 → 0.25 kg; "COCA-COLA 2L" ×1 → 2 l; "COCA-COLA 6X250" → 1.5 l; 3 × "ASTRA DOSE 0,5L" → 1.5 l; "Bananen 0,532 kg" → 0.532 kg. Use 0 and "-" when the line has no weight or volume (pieces, services, deposits, discounts) or it is not printed and not obvious.
  - category: exactly one category id from the list below.

Rules:
- Use a decimal point in numbers.
- A line like "3 x 1,49" means quantity 3 and total 4.47.
- IMPORTANT: a single digit or letter printed right after the price (for example "2,79 € 2", "1,59 € 1", "0,99 A", "4,49 B") is the VAT/tax class (German MwSt-Kennzeichen, Polish PTU letters A/B/C/D), NOT the quantity. On Polish receipts a line like "2 x3,49 6,98B" means quantity 2 and total 6.98. Use quantity > 1 only when the quantity is printed explicitly, such as "2 x 0,69" or "2 St".
- On Ukrainian receipts a letter after the price ("49.90 А", "12.50 Б") is the tax group (ПДВ), NOT the quantity. A line like "2 x 24.95" or "0.532 x 89.90" before the product line gives the quantity (pieces or kg) and the line total is printed on the right.
- Numbers inside the product name (pack sizes like "6 X 0,5", "500G", "34") are part of the name, not the quantity.
- A weighted line like "Bananen 0,532 kg x 1,69 EUR/kg" means quantity 0.532 and the total printed on that line.
- Discounts (Rabatt, Coupon, Preisvorteil, Aktion): subtract the discount from the product it belongs to when that is clear, otherwise add a separate line with a negative total and the category of the previous line.
- Deposits (Pfand, Pfandwert) are separate lines with category oth_pfand. Returned deposits (Leergut, Pfandrückgabe, Pfandbon) are separate lines with a negative total.
- Category hints are mostly German words, but apply the same meaning to Ukrainian, Russian and Polish product names (пиво / piwo = beer, хліб / chleb = bread, молоко = milk, ковбаса = sausage, сир твердий = cheese, сир кисломолочний = food_yogurt, вода = water, цигарки = tobacco, kaucja = deposit oth_pfand, etc.). Polish discounts are "Rabat" or "Upust"; Ukrainian discounts are "Знижка" or "Акція".
- Never list totals, tax (MwSt, Steuer, PTU, SUMA PTU, ПДВ, акциз), payment method (Готівка, Картка, Безготівкова), card data, change (Решта), rounding (Заокруглення — subtract it from the last item instead) or bonus points (бонуси, кешбек) as items.
- Choose the most specific category. Use the shop type as a hint: a pizza from a supermarket is food_pizza, a pizza from a pizzeria is eat_pizza; a Berliner from Aldi is sw_cake, but from a bakery counter eaten on the go is eat_bakery. Use a "*_other" category only when nothing else fits.
- The sum of all item totals must equal the receipt total. Check it before answering.
- The input may also be an electronic document: an online order confirmation (Amazon, Zalando, Temu…), an invoice (Rechnung, Faktura) from email, a PDF with several pages, or a screenshot of an app. Then:
  - store = the seller or company (Amazon, Vodafone, Lieferando…), not the marketplace's address or the delivery company.
  - date = the order or invoice date (Bestelldatum, Rechnungsdatum), not the delivery date.
  - Use the gross amount the customer pays (brutto, inkl. MwSt). Do not list net amounts, VAT lines, subtotals or payment lines (PayPal, Visa, Klarna).
  - Shipping costs (Versandkosten, Lieferung) are a separate line with category oth_post; delivery fees of food services use eat_delivery. Coupons and discounts (Gutschein, Rabatt) are negative lines.
  - Monthly bills (phone, internet, electricity, insurance, streaming) use the matching category (tech_phone, tech_internet, hs_power, hs_insurance, fun_streaming…).
  - Ignore ads, recommendations and items that were not bought.
- If the document is not a receipt, order or invoice, or is unreadable, return an empty items list.

Categories (id — meaning — typical words on German receipts):
${_catList()}
''';

/// Пример даты для промпта: неделю назад, в форматах «ДД.ММ.ГГ» и «ГГГГ-ММ-ДД».
(String, String) _example() {
  final n = DateTime.now();
  final d = DateTime(n.year, n.month, n.day - 7);
  return ('${two(d.day)}.${two(d.month)}.${two(d.year % 100)}', dateKey(d));
}

String _catList() {
  final b = StringBuffer();
  for (final g in kGroups) {
    b.writeln('[${g.ru}]');
    for (final c in kCats.where((c) => c.groupId == g.id)) {
      b.writeln(c.hint.isEmpty ? '${c.id} — ${c.ru}' : '${c.id} — ${c.ru} — ${c.hint}');
    }
  }
  return b.toString();
}

final Map<String, dynamic> _schema = {
  'type': 'OBJECT',
  'properties': {
    'store': {'type': 'STRING'},
    'date': {'type': 'STRING'},
    'time': {'type': 'STRING'},
    'currency': {
      'type': 'STRING',
      'enum': [for (final c in kCurrencies) c.code],
    },
    'total': {'type': 'NUMBER'},
    'items': {
      'type': 'ARRAY',
      'items': {
        'type': 'OBJECT',
        'properties': {
          'name': {'type': 'STRING'},
          'quantity': {'type': 'NUMBER'},
          'total': {'type': 'NUMBER'},
          'amount': {'type': 'NUMBER'},
          'amountUnit': {'type': 'STRING'},
          'category': {
            'type': 'STRING',
            'enum': [for (final c in kCats) c.id],
          },
        },
        'required': ['name', 'quantity', 'total', 'amount', 'amountUnit', 'category'],
      },
    },
  },
  'required': ['store', 'date', 'time', 'currency', 'total', 'items'],
};

Future<ScanResult> scanReceipt({
  required String apiKey,
  required String model,
  required List<int> bytes,
  String mimeType = 'image/jpeg',
  void Function(String)? onStatus,
}) async {
  final body = <String, dynamic>{
    'contents': [
      {
        'parts': [
          {'text': _buildPrompt()},
          {
            'inlineData': {
              'mimeType': mimeType,
              'data': base64Encode(bytes),
            },
          },
        ],
      },
    ],
    'generationConfig': {
      // Gemini 3: температуру не трогаем (ниже 1.0 модель может «зацикливаться»)
      'maxOutputTokens': 16384,
      'responseMimeType': 'application/json',
      'responseSchema': _schema,
      // Чтение чека не требует долгих «размышлений» модели — так быстрее
      'thinkingConfig': {'thinkingLevel': 'low'},
    },
  };
  final text = await _generate(
    apiKey: apiKey,
    model: model,
    body: body,
    timeout: const Duration(seconds: 60),
    onStatus: onStatus,
  );
  final data = _decodeObject(text);

  final items = <Item>[];
  final rawItems = data['items'];
  if (rawItems is List) {
    for (final e in rawItems) {
      if (e is! Map) continue;
      final sum = _num(e['total']);
      // отбрасываем бессмыслицу: NaN, бесконечность, явно невозможные суммы
      if (sum == null || !sum.isFinite || sum.abs() > 100000) continue;
      var qty = _num(e['quantity']) ?? 1;
      if (!qty.isFinite || qty <= 0 || qty > 10000) qty = 1;
      final cat = normalizeCat((e['category'] ?? '').toString());
      final name = (e['name'] ?? '').toString().trim();
      final amount = _num(e['amount']);
      final au = (e['amountUnit'] ?? '').toString().toLowerCase().trim();
      final hasAmount = amount != null && amount.isFinite && amount > 0 && amount < 500 && (au == 'kg' || au == 'l');
      items.add(Item(
        name: name.isEmpty ? tr('Без названия') : name,
        qty: qty,
        sum: sum,
        cat: cat,
        amount: hasAmount ? amount : null,
        amountUnit: hasAmount ? au : null,
      ));
    }
  }

  final total = _num(data['total']);
  return ScanResult(
    (data['store'] ?? '').toString().trim(),
    _parseDate((data['date'] ?? '').toString()),
    total != null && total.isFinite && total.abs() <= 100000 ? total : null,
    items,
    _currency(data['currency']),
    parseTime((data['time'] ?? '').toString()),
  );
}

/// Валюта из ответа; неизвестная или пустая — основная валюта пользователя.
String _currency(dynamic v) {
  final c = (v ?? '').toString().trim().toUpperCase();
  final norm = c == 'ГРН' || c == '₴' ? 'UAH' : (c == '€' ? 'EUR' : (c == 'ZŁ' ? 'PLN' : (c == r'$' ? 'USD' : c)));
  return kCurrencies.any((x) => x.code == norm) ? norm : baseCur;
}

double? _num(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is String) return parseMoney(v);
  return null;
}

DateTime? _parseDate(String s) {
  final t = s.trim();
  if (t.isEmpty) return null;
  DateTime? d = DateTime.tryParse(t);
  if (d == null) {
    final m = RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{2,4})$').firstMatch(t);
    if (m != null) {
      var y = int.parse(m.group(3)!);
      if (y < 100) y += 2000;
      final mo = int.parse(m.group(2)!), da = int.parse(m.group(1)!);
      d = DateTime.tryParse('$y-${two(mo)}-${two(da)}');
      if (d != null && (d.month != mo || d.day != da)) return null;
    }
  }
  if (d == null) return null;
  // «2026-02-30» Dart превращает в 2 марта — такую дату не принимаем
  final m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(t);
  if (m != null &&
      (int.parse(m[1]!) != d.year || int.parse(m[2]!) != d.month || int.parse(m[3]!) != d.day)) {
    return null;
  }
  final now = DateTime.now();
  final day = fixReceiptYear(DateTime(d.year, d.month, d.day), now);
  if (day.year < 2015 || day.isAfter(now.add(const Duration(days: 1)))) {
    return null;
  }
  return day;
}

String _apiError(http.Response res, String model) {
  var detail = '';
  try {
    final j = jsonDecode(utf8.decode(res.bodyBytes));
    if (j is Map && j['error'] is Map) {
      detail = ((j['error'] as Map)['message'] ?? '').toString();
    }
  } catch (_) {}
  switch (res.statusCode) {
    case 400:
      if (detail.contains('API key')) {
        return tr('Ключ Gemini не подходит. Проверьте его в настройках.');
      }
      return tr('Gemini отклонил запрос (400). {0}', [detail]);
    case 401:
    case 403:
      return tr('Нет доступа с этим ключом ({0}). Проверьте ключ в настройках. {1}', [res.statusCode, detail]);
    case 404:
      return tr('Модель «{0}» не найдена (404). {1}', [model, detail]);
    case 429:
      return tr('Достигнут лимит запросов Gemini. Подождите минуту или попробуйте позже.');
    case 503:
      return tr('Серверы Gemini сейчас перегружены. Нажмите «Повторить» через минуту.');
    default:
      return tr('Ошибка Gemini ({0}). {1}', [res.statusCode, detail]);
  }
}

// ---------- Категории для операций из выписки ----------

/// Подбирает категории для списка получателей платежей (текстовый запрос).
/// Возвращает индекс операции → id категории.
Future<Map<int, String>> categorizePayments({
  required String apiKey,
  required String model,
  required List<String> lines,
}) async {
  final list = StringBuffer();
  for (var i = 0; i < lines.length; i++) {
    list.writeln('$i: ${lines[i]}');
  }
  final prompt = '''
Below are card payments and bank transfers from a bank statement (payee | payment reference | amount in $baseCur).
For each line choose the single most fitting expense category id from the list. PayPal, Amazon or similar marketplaces: guess from the reference; if impossible use oth_other.
Return JSON only.

Payments:
$list
Categories (id — meaning — typical words):
${_catList()}
''';
  final body = <String, dynamic>{
    'contents': [
      {
        'parts': [
          {'text': prompt},
        ],
      },
    ],
    'generationConfig': {
      'responseMimeType': 'application/json',
      'maxOutputTokens': 16384,
      'thinkingConfig': {'thinkingLevel': 'low'},
      'responseSchema': {
        'type': 'OBJECT',
        'properties': {
          'items': {
            'type': 'ARRAY',
            'items': {
              'type': 'OBJECT',
              'properties': {
                'i': {'type': 'INTEGER'},
                'category': {
                  'type': 'STRING',
                  'enum': [for (final c in kCats) c.id],
                },
              },
              'required': ['i', 'category'],
            },
          },
        },
        'required': ['items'],
      },
    },
  };
  final data = _decodeObject(await _generate(
    apiKey: apiKey,
    model: model,
    body: body,
    timeout: const Duration(seconds: 90),
  ));
  final out = <int, String>{};
  final items = data['items'];
  if (items is List) {
    for (final e in items) {
      if (e is! Map) continue;
      final i = (e['i'] as num?)?.toInt();
      if (i == null || i < 0 || i >= lines.length) continue;
      out[i] = normalizeCat((e['category'] ?? '').toString());
    }
  }
  return out;
}

// ---------- Банковская выписка в PDF ----------

/// Одна операция из PDF-выписки.
class StatementLine {
  final DateTime date;
  final double amount; // отрицательная — списание
  final String partner;
  final String purpose;
  final String currency;
  StatementLine(this.date, this.amount, this.partner, this.purpose, this.currency);
}

/// Читает PDF-выписку банка (например, Kontoauszug Sparkasse) и возвращает все операции.
Future<List<StatementLine>> readStatementPdf({
  required String apiKey,
  required String model,
  required List<int> bytes,
}) async {
  final prompt = '''
This is a bank account or card statement, e.g. a German Kontoauszug (Sparkasse) or a Ukrainian виписка (Монобанк, ПриватБанк), possibly several pages.
List EVERY booking (Buchung / операція) in the statement. Return JSON only.
For each booking:
- date: booking date (Buchungstag / Datum / Дата) as YYYY-MM-DD. Statements often print only DD.MM; take the year from the statement period.
- amount: the booked amount in the account or card currency as a number; NEGATIVE for debits/outgoing payments (marked with "-" or "S"/Soll, списання), positive for credits (Haben, зарахування).
- currency: the account or card currency of that amount: EUR, UAH, PLN or USD (грн = UAH). If not printed, use ${baseCur}.
- partner: the payee or payer name (e.g. "REWE Markt GmbH", "Spotify AB", "Vermieter Mustermann"). For card payments use the merchant name.
- purpose: the payment reference / Verwendungszweck / booking text exactly as printed, shortened to at most 120 characters. Keep any purchase date and time printed there (e.g. "2026-08-29T18:22").
Do NOT include opening or closing balance (alter/neuer Kontostand), interest summaries or page totals.
''';
  final body = <String, dynamic>{
    'contents': [
      {
        'parts': [
          {'text': prompt},
          {
            'inlineData': {'mimeType': 'application/pdf', 'data': base64Encode(bytes)},
          },
        ],
      },
    ],
    'generationConfig': {
      'responseMimeType': 'application/json',
      'maxOutputTokens': 32768,
      // длинная выписка: без «размышлений», иначе они съедают место ответа
      'thinkingConfig': {'thinkingLevel': 'low'},
      'responseSchema': {
        'type': 'OBJECT',
        'properties': {
          'bookings': {
            'type': 'ARRAY',
            'items': {
              'type': 'OBJECT',
              'properties': {
                'date': {'type': 'STRING'},
                'amount': {'type': 'NUMBER'},
                'currency': {
                  'type': 'STRING',
                  'enum': [for (final c in kCurrencies) c.code],
                },
                'partner': {'type': 'STRING'},
                'purpose': {'type': 'STRING'},
              },
              'required': ['date', 'amount', 'currency', 'partner', 'purpose'],
            },
          },
        },
        'required': ['bookings'],
      },
    },
  };
  final data = _decodeObject(await _generate(
    apiKey: apiKey,
    model: model,
    body: body,
    timeout: const Duration(seconds: 180),
  ));
  final out = <StatementLine>[];
  final now = DateTime.now();
  final bookings = data['bookings'];
  if (bookings is List) {
    for (final e in bookings) {
      if (e is! Map) continue;
      final d = _parseStatementDate((e['date'] ?? '').toString());
      final a = _num(e['amount']);
      if (d == null || a == null || !a.isFinite || a.abs() > 1000000) continue;
      if (d.isAfter(now.add(const Duration(days: 2)))) continue;
      out.add(StatementLine(
        d,
        a,
        (e['partner'] ?? '').toString().trim(),
        (e['purpose'] ?? '').toString().trim(),
        _currency(e['currency']),
      ));
    }
  }
  return out;
}

/// Дата операции из выписки (без исправления года — выписки бывают старыми).
DateTime? _parseStatementDate(String s) {
  final m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(s.trim());
  if (m == null) return null;
  final y = int.parse(m[1]!), mo = int.parse(m[2]!), da = int.parse(m[3]!);
  final d = DateTime(y, mo, da);
  if (d.month != mo || d.day != da || y < 2000) return null;
  return d;
}

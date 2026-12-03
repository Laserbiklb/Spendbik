import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'format.dart';
import 'models.dart';
import 'i18n.dart';
import 'photos.dart';
import 'bank.dart';
import 'queue.dart';
import 'rates.dart';

/// Единое хранилище приложения. Данные лежат в одном JSON-файле во внутренней
/// папке приложения. Каждая запись пишется через временный файл, а прошлая
/// версия сохраняется как .bak.json — если основной файл повредится,
/// данные восстановятся из копии.
class AppStore extends ChangeNotifier {
  List<Receipt> receipts = [];
  List<Recurring> recurring = [];

  /// Чеки, которые ждут распознавания.
  List<PendingScan> pendingScans = [];

  /// Операции из банковских выписок.
  List<BankTx> bankTxs = [];

  /// Какую категорию пользователь выбрал для получателя платежа (запоминаем).
  Map<String, String> merchantCats = {};

  /// Получатели, про которых сказали «это не подписка».
  Set<String> notSubs = {};

  /// Что регулярные траты добавили при этом запуске — показываем на главной.
  List<String> autoAdded = [];

  String apiKey = '';
  String model = 'gemini-3.1-flash-lite';
  String themeMode = 'system'; // system | dark | light
  String lang = 'system'; // system | ru | en | fr
  DateTime? lastExport;

  /// Срок хранения фото чеков: auto | 1 | 3 | 12 | 24 (месяцев) | 0 (не сохранять).
  String photoMode = 'auto';

  /// Итог недели в трее.
  bool weeklyNotif = true;

  /// Неделя (ключ даты понедельника), карточку которой закрыли на главной.
  String weeklyDismissed = '';

  /// Год, итоги которого уже посмотрели/закрыли.
  int wrappedSeen = 0;

  /// Разрешение на уведомления уже спрашивали.
  bool notifAsked = false;

  /// Знакомство с приложением уже показано.
  bool onboarded = false;

  /// Версия, чьё «Что нового» уже показано ('' — не записано).
  String seenVersion = '';

  /// Когда последний раз проверяли обновления на GitHub.
  DateTime? lastUpdateCheck;

  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);

  bool loaded = false;
  String? loadError;

  File? _file;
  File? _bak;
  Future<void> _saving = Future<void>.value();

  /// Фоновый режим: только читаем файл, ничего не сохраняем.
  bool _readOnly = false;

  Future<void> load() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      _file = File('${dir.path}/expenses_data.json');
      _bak = File('${dir.path}/expenses_data.bak.json');
      Map<String, dynamic>? data;
      var mainBroken = false;
      if (await _file!.exists()) {
        try {
          data = _readMap(await _file!.readAsString());
        } catch (_) {
          mainBroken = true;
        }
      }
      if (data == null && await _bak!.exists()) {
        try {
          data = _readMap(await _bak!.readAsString());
          loadError = tr('Основной файл данных был повреждён. Данные восстановлены из резервной копии внутри приложения.');
        } catch (_) {
          loadError = tr('Не удалось прочитать файл данных.');
        }
      } else if (data == null && mainBroken) {
        loadError = tr('Не удалось прочитать файл данных.');
      }
      if (data != null) _apply(data);
    } catch (e) {
      loadError = tr('Ошибка загрузки данных: {0}', [e]);
    }
    appLang = resolveLang(lang);
    if (!_baseKnown) baseCur = _guessBase();
    final fixedYears = _fixYears();
    loaded = true;
    if (fixedYears > 0) _save();
    await mergeBackground();
    applyRecurring();
    cleanupPhotos();
    notifyListeners();
  }

  Map<String, dynamic> _readMap(String text) {
    final j = jsonDecode(text);
    if (j is! Map) throw const FormatException('not a map');
    return Map<String, dynamic>.from(j);
  }

  void _apply(Map<String, dynamic> data) {
    final s = data['settings'];
    if (s is Map) {
      apiKey = (s['apiKey'] ?? '').toString();
      final m = (s['model'] ?? '').toString().trim();
      if (m.isNotEmpty) model = m;
      final t = (s['theme'] ?? 'system').toString();
      if (t == 'dark' || t == 'light' || t == 'system') themeMode = t;
      final lg = (s['lang'] ?? 'system').toString();
      lang = (lg == 'system' || kLangs.contains(lg)) ? lg : 'system';
      final pm = (s['photoMode'] ?? 'auto').toString();
      if (const ['auto', '0', '1', '3', '12', '24'].contains(pm)) photoMode = pm;
      weeklyNotif = s['weekly'] != false;
      weeklyDismissed = (s['weeklyDismissed'] ?? '').toString();
      wrappedSeen = (s['wrappedSeen'] as num?)?.toInt() ?? 0;
      notifAsked = s['notifAsked'] == true;
      onboarded = s['onboarded'] == true;
      seenVersion = (s['seenVersion'] ?? '').toString();
      final uc = s['updateCheck'];
      if (uc is String) lastUpdateCheck = DateTime.tryParse(uc);
      final bc = (s['base'] ?? '').toString();
      if (kBaseCurrencies.contains(bc)) {
        baseCur = bc;
        _baseKnown = true;
      } else if (onboarded) {
        // данные из версии до выбора валюты — всё было в евро
        baseCur = 'EUR';
        _baseKnown = true;
      }
      final mc = s['merchantCats'];
      if (mc is Map) {
        merchantCats = {
          for (final e in mc.entries) e.key.toString(): normalizeCat(e.value.toString()),
        };
      }
      final ns = s['notSubs'];
      if (ns is List) notSubs = {for (final e in ns) e.toString()};
      final le = s['lastExport'];
      if (le is String) lastExport = DateTime.tryParse(le);
    }
    final list = data['receipts'];
    if (list is List) {
      final out = <Receipt>[];
      for (final e in list) {
        final r = Receipt.fromJson(e);
        if (r != null) out.add(r);
      }
      receipts = out;
    }
    final pend = data['pending'];
    if (pend is List) {
      final out = <PendingScan>[];
      for (final e in pend) {
        final p = PendingScan.fromJson(e);
        if (p != null) out.add(p);
      }
      pendingScans = out;
    }
    final bank = data['bank'];
    if (bank is List) {
      final out = <BankTx>[];
      for (final e in bank) {
        final t = BankTx.fromJson(e);
        if (t != null) out.add(t);
      }
      bankTxs = out;
    }
    final rec = data['recurring'];
    if (rec is List) {
      final out = <Recurring>[];
      for (final e in rec) {
        final r = Recurring.fromJson(e);
        if (r != null) out.add(r);
      }
      recurring = out;
    }
  }

  Map<String, dynamic> _toJson() => {
        'v': 1,
        'settings': {
          'apiKey': apiKey,
          'model': model,
          'theme': themeMode,
          'lang': lang,
          'lastExport': lastExport?.toIso8601String(),
          'photoMode': photoMode,
          'weekly': weeklyNotif,
          'weeklyDismissed': weeklyDismissed,
          'wrappedSeen': wrappedSeen,
          'notifAsked': notifAsked,
          'onboarded': onboarded,
          'base': baseCur,
          'seenVersion': seenVersion,
          'updateCheck': lastUpdateCheck?.toIso8601String(),
          'merchantCats': merchantCats,
          'notSubs': notSubs.toList(),
        },
        'bank': bankTxs.map((e) => e.toJson()).toList(),
        'pending': pendingScans.map((e) => e.toJson()).toList(),
        'receipts': receipts.map((e) => e.toJson()).toList(),
        'recurring': recurring.map((e) => e.toJson()).toList(),
      };

  /// Загрузка для фоновой работы: без сохранений и без регулярных трат.
  Future<bool> loadReadOnly() async {
    _readOnly = true;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/expenses_data.json');
      final b = File('${dir.path}/expenses_data.bak.json');
      Map<String, dynamic>? data;
      if (await f.exists()) {
        try {
          data = _readMap(await f.readAsString());
        } catch (_) {}
      }
      if (data == null && await b.exists()) {
        data = _readMap(await b.readAsString());
      }
      if (data == null) return false;
      _apply(data);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Забрать то, что распознал фон, пока приложение было закрыто.
  Future<void> mergeBackground() async {
    if (_readOnly || !loaded) return;
    var changed = false;
    try {
      final d = await bgResultsDir();
      await for (final e in d.list()) {
        if (e is! File || !e.path.endsWith('.json')) continue;
        final name = e.uri.pathSegments.last;
        final pid = name.substring(0, name.length - 5);
        try {
          final j = jsonDecode(await e.readAsString());
          final idx = pendingScans.indexWhere((p) => p.id == pid);
          if (j is Map && j['ok'] == true) {
            final r = Receipt.fromJson(j['receipt']);
            if (r != null && !receipts.any((x) => x.id == r.id)) {
              receipts.add(r);
            }
            if (idx >= 0) {
              deletePhotoFile(pendingScans[idx].file);
              pendingScans.removeAt(idx);
            }
          } else if (j is Map && idx >= 0) {
            final p = pendingScans[idx];
            p.attempts++;
            p.failed = true;
            p.lastError = (j['error'] ?? '').toString();
          }
          changed = true;
        } catch (_) {}
        await e.delete();
      }
    } catch (_) {}
    if (changed) {
      matchTransactions(bankTxs, receipts);
      notifyListeners();
      _save();
    }
  }

  Future<void> _save() {
    if (_readOnly) return Future<void>.value();
    _saving = _saving.then((_) => _doSave()).catchError((Object e) {
      debugPrint('save error: $e');
    });
    return _saving;
  }

  Future<void> _doSave() async {
    final f = _file;
    final b = _bak;
    if (f == null || b == null) return;
    final text = jsonEncode(_toJson());
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(text, flush: true);
    if (await f.exists()) {
      await f.copy(b.path);
    }
    await tmp.rename(f.path);
  }

  // ---------- Чеки ----------

  List<Receipt> sortedReceipts() {
    final l = List<Receipt>.from(receipts);
    l.sort((a, b) {
      final c = b.date.compareTo(a.date);
      return c != 0 ? c : b.id.compareTo(a.id);
    });
    return l;
  }

  void addReceipt(Receipt r) {
    receipts.add(r);
    // Если для этого чека уже была операция из выписки — она больше не «не записана».
    matchTransactions(bankTxs, receipts);
    month = DateTime(r.date.year, r.date.month);
    notifyListeners();
    _save();
  }

  void updateReceipt(Receipt r) {
    final i = receipts.indexWhere((e) => e.id == r.id);
    if (i < 0) {
      receipts.add(r);
    } else {
      receipts[i] = r;
    }
    notifyListeners();
    _save();
  }

  void deleteReceipt(String id) {
    for (final r in receipts) {
      if (r.id == id) deletePhotoFile(r.photo);
    }
    // Операция из выписки, связанная с этим чеком, снова ждёт проверки.
    for (final t in bankTxs) {
      if (t.receiptId == id) {
        t.receiptId = null;
        t.status = 'new';
      }
    }
    receipts.removeWhere((e) => e.id == id);
    notifyListeners();
    _save();
  }

  // ---------- Регулярные траты ----------

  void saveRecurring(Recurring r) {
    final i = recurring.indexWhere((e) => e.id == r.id);
    if (i < 0) {
      recurring.add(r);
    } else {
      recurring[i] = r;
    }
    applyRecurring();
    notifyListeners();
    _save();
  }

  void deleteRecurring(String id) {
    recurring.removeWhere((e) => e.id == id);
    notifyListeners();
    _save();
  }

  void clearAutoAdded() {
    autoAdded = [];
    notifyListeners();
  }

  /// Добавляет регулярные траты за все наступившие дни, которые ещё не добавлены.
  /// Уже сохранённые чеки не трогает; повторный вызов ничего не задваивает.
  void applyRecurring() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final thisMonth = DateTime(now.year, now.month);
    final ids = {for (final r in receipts) r.id};
    var changed = false;
    for (final t in recurring) {
      final last = t.last;
      var m = last == null
          ? t.start
          : DateTime(last.year, last.month + 1);
      while (!m.isAfter(thisMonth)) {
        final dim = DateTime(m.year, m.month + 1, 0).day;
        final day = DateTime(m.year, m.month, t.day > dim ? dim : t.day);
        if (day.isAfter(today)) break;
        final rid = t.receiptId(m);
        if (!ids.contains(rid)) {
          receipts.add(Receipt(
            id: rid,
            store: t.name,
            date: day,
            source: 'recurring',
            items: [Item(name: t.name, sum: t.sum, cat: t.cat)],
          ));
          ids.add(rid);
          autoAdded.add('${t.name} ${money(t.sum)} $baseSym');
        }
        t.last = m;
        changed = true;
        m = DateTime(m.year, m.month + 1);
      }
    }
    if (changed) {
      notifyListeners();
      _save();
    }
  }

  // ---------- Месяц ----------

  bool get canGoNext {
    final now = DateTime.now();
    return month.isBefore(DateTime(now.year, now.month));
  }

  void setMonth(DateTime m) {
    final n = DateTime(m.year, m.month);
    final now = DateTime.now();
    if (n.isAfter(DateTime(now.year, now.month))) return;
    month = n;
    notifyListeners();
  }

  void shiftMonth(int delta) {
    final n = DateTime(month.year, month.month + delta);
    final now = DateTime.now();
    if (n.isAfter(DateTime(now.year, now.month))) return;
    month = n;
    notifyListeners();
  }

  // ---------- Настройки ----------

  void saveSettings({required String key, required String modelName}) {
    apiKey = key.trim();
    final m = modelName.trim();
    if (m.isNotEmpty) model = m;
    notifyListeners();
    _save();
  }

  /// Изменить настройки без отдельного метода на каждую.
  void updateSettings(void Function() change) {
    change();
    notifyListeners();
    _save();
  }

  /// Сохранить изменения в чеках (например, после очистки фото).
  void touch() {
    notifyListeners();
    _save();
  }

  // ---------- Очередь распознавания ----------

  void addPending(PendingScan p) {
    pendingScans.add(p);
    notifyListeners();
    _save();
  }

  void removePending(String id) {
    for (final p in pendingScans) {
      if (p.id == id) deletePhotoFile(p.file);
    }
    pendingScans.removeWhere((p) => p.id == id);
    notifyListeners();
    _save();
  }

  void touchPending() {
    notifyListeners();
    _save();
  }

  /// Чек из очереди распознан: добавляем трату (с пометкой «проверить»).
  Future<void> finishPending(PendingScan p, Receipt r, File file) async {
    if (!r.isBase) {
      r.rate = await fetchRate(r.cur, r.date) ?? lastKnownRate(r.cur) ?? 0;
    }
    try {
      final bytes = await file.readAsBytes();
      r.photo = await savePhoto(r.id, bytes, p.mime);
    } catch (_) {}
    deletePhotoFile(p.file);
    pendingScans.removeWhere((e) => e.id == p.id);
    if (!receipts.any((x) => x.id == r.id)) receipts.add(r);
    matchTransactions(bankTxs, receipts);
    notifyListeners();
    _save();
  }

  /// Чеки, распознанные в фоне и ещё не проверенные.
  List<Receipt> get toReview =>
      receipts.where((r) => r.review).toList()..sort((a, b) => b.date.compareTo(a.date));

  // ---------- Банк ----------

  /// Операции, которые ждут проверки.
  List<BankTx> get pendingBank =>
      bankTxs.where((t) => t.status == 'new').toList()
        ..sort((a, b) => b.date.compareTo(a.date));

  /// Добавляет операции из выписки. Возвращает (новых, уже были, нашли чек).
  (int, int, int) importBank(List<BankTx> txs) {
    final have = {for (final t in bankTxs) t.id};
    var added = 0;
    var dup = 0;
    final fresh = <BankTx>[];
    for (final t in txs) {
      if (have.contains(t.id)) {
        dup++;
        continue;
      }
      have.add(t.id);
      bankTxs.add(t);
      fresh.add(t);
      added++;
    }
    final matched = matchTransactions(fresh, receipts);
    notifyListeners();
    _save();
    return (added, dup, matched);
  }

  /// Подсказка категории для получателя: что выбирали раньше, иначе по словам.
  String suggestCat(BankTx t) =>
      merchantCats[normName(t.title)] ?? guessCategory('${t.partner} ${t.purpose}', mcc: t.mcc);

  /// Записать операцию из выписки как трату.
  void addBankTx(BankTx t, String name, String cat) {
    final r = Receipt(
      id: 'bank-${t.id}',
      store: name.trim().isEmpty ? t.title : name.trim(),
      date: t.date,
      source: 'bank',
      items: [Item(name: name.trim().isEmpty ? t.title : name.trim(), sum: t.amount, cat: cat)],
    );
    receipts.add(r);
    t.status = 'added';
    t.receiptId = r.id;
    merchantCats[normName(t.title)] = cat;
    notifyListeners();
    _save();
  }

  void ignoreBankTx(BankTx t) {
    t.status = 'ignored';
    notifyListeners();
    _save();
  }

  /// Подписки, которые стоит предложить добавить в регулярные траты.
  List<SubscriptionHint> get subscriptionHints {
    final all = List<Receipt>.from(receipts);
    for (final t in bankTxs) {
      if (t.status != 'new' && t.status != 'ignored') continue;
      all.add(Receipt(
        id: 'pseudo-${t.id}',
        store: t.title,
        date: t.date,
        items: [Item(name: t.title, sum: t.amount, cat: suggestCat(t))],
      ));
    }
    return findSubscriptions(all, recurring, notSubs);
  }

  void dismissSubscription(String key) {
    notSubs.add(key);
    notifyListeners();
    _save();
  }

  /// Сделать подсказку регулярной тратой. Начинаем со следующего месяца
  /// после последней оплаты, чтобы не задвоить уже записанное.
  void acceptSubscription(SubscriptionHint h) {
    final l = h.lastDate;
    recurring.add(Recurring(
      id: newId(),
      name: h.name,
      sum: double.parse(h.amount.toStringAsFixed(2)),
      cat: h.cat,
      day: h.day,
      start: DateTime(l.year, l.month + 1),
    ));
    applyRecurring();
    notifyListeners();
    _save();
  }

  /// Похожий чек уже есть? Тот же магазин, дата и сумма.
  Receipt? findDuplicate(Receipt r) {
    final k = normName(r.store);
    for (final e in receipts) {
      if (e.id == r.id) continue;
      if (e.date.year != r.date.year ||
          e.date.month != r.date.month ||
          e.date.day != r.date.day) {
        continue;
      }
      if ((e.total - r.total).abs() > 0.009) continue;
      if (normName(e.store) != k) continue;
      return e;
    }
    return null;
  }

  bool _baseKnown = false;

  /// Чинит год у уже сохранённых сканов (до версии 1.2.1 Gemini иногда ставил 2025 вместо 2026).
  int _fixYears() {
    var n = 0;
    for (final r in receipts) {
      if (r.source != 'scan') continue;
      final t = idTime(r.id);
      if (t == null) continue;
      final f = fixReceiptYear(r.date, t);
      if (f != r.date) {
        r.date = f;
        n++;
      }
    }
    return n;
  }

  /// Основная валюта для нового пользователя: гривна для Украины, иначе евро.
  String _guessBase() {
    final loc = PlatformDispatcher.instance.locale;
    if (loc.languageCode == 'uk' || loc.countryCode == 'UA') return 'UAH';
    return 'EUR';
  }

  /// Основную валюту можно менять, только пока нет трат — иначе старые суммы
  /// и курсы перестанут сходиться.
  bool get canChangeBase => receipts.isEmpty && recurring.isEmpty && bankTxs.isEmpty;

  void setBaseCur(String code) {
    if (!kBaseCurrencies.contains(code) || code == baseCur || !canChangeBase) return;
    baseCur = code;
    _baseKnown = true;
    notifyListeners();
    _save();
  }

  void setLang(String l) {
    lang = l;
    appLang = resolveLang(l);
    notifyListeners();
    _save();
  }

  void setTheme(String mode) {
    themeMode = mode;
    notifyListeners();
    _save();
  }

  // ---------- Резервная копия ----------

  /// Напоминание о копии: если есть данные и копии давно не было.
  bool get needsBackupHint {
    if (receipts.length < 3) return false;
    final le = lastExport;
    if (le == null) return true;
    return DateTime.now().difference(le).inDays >= 14;
  }

  /// Текст резервной копии. Ключ Gemini в неё НЕ попадает.
  String exportJson() {
    return jsonEncode({
      'v': 1,
      'receipts': receipts.map((e) => e.toJson()).toList(),
      'recurring': recurring.map((e) => e.toJson()).toList(),
      'bank': bankTxs.map((e) => e.toJson()).toList(),
    });
  }

  void markExported() {
    lastExport = DateTime.now();
    notifyListeners();
    _save();
  }

  /// Добавляет чеки из копии, ничего не удаляя. Возвращает число добавленных,
  /// либо null, если текст не похож на резервную копию.
  int? importJson(String text) {
    try {
      final j = jsonDecode(text.trim());
      if (j is! Map) return null;
      final list = j['receipts'];
      if (list is! List) return null;
      final have = <String>{};
      for (final r in receipts) {
        have.add(r.id);
      }
      var added = 0;
      for (final e in list) {
        final r = Receipt.fromJson(e);
        if (r == null || have.contains(r.id)) continue;
        receipts.add(r);
        have.add(r.id);
        added++;
      }
      final rec = j['recurring'];
      if (rec is List) {
        final haveRec = {for (final r in recurring) r.id};
        for (final e in rec) {
          final r = Recurring.fromJson(e);
          if (r == null || haveRec.contains(r.id)) continue;
          recurring.add(r);
          added++;
        }
      }
      final bank = j['bank'];
      if (bank is List) {
        final haveTx = {for (final t in bankTxs) t.id};
        for (final e in bank) {
          final t = BankTx.fromJson(e);
          if (t == null || haveTx.contains(t.id)) continue;
          bankTxs.add(t);
        }
      }
      if (added > 0) {
        notifyListeners();
        _save();
      }
      return added;
    } catch (_) {
      return null;
    }
  }
}

final AppStore store = AppStore();

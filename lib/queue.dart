import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'gemini.dart';
import 'i18n.dart';
import 'models.dart';
import 'photos.dart';
import 'rates.dart';
import 'store.dart';

/// Чек, который ждёт распознавания (не было интернета или кончился лимит Gemini).
class PendingScan {
  final String id;
  final DateTime added;
  final String file; // имя файла в папке receipts
  final String mime;
  int attempts;
  String? lastError;

  /// true — Gemini ответил, что прочитать нельзя (повторять бессмысленно).
  bool failed;

  PendingScan({
    required this.id,
    required this.added,
    required this.file,
    required this.mime,
    this.attempts = 0,
    this.lastError,
    this.failed = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'at': added.toIso8601String(),
        'f': file,
        'm': mime,
        'n': attempts,
        if (lastError != null) 'e': lastError,
        if (failed) 'x': true,
      };

  static PendingScan? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final at = DateTime.tryParse((raw['at'] ?? '').toString());
    final f = raw['f'];
    if (at == null || f is! String) return null;
    return PendingScan(
      id: (raw['id'] ?? newId()).toString(),
      added: at,
      file: f,
      mime: (raw['m'] ?? 'image/jpeg').toString(),
      attempts: (raw['n'] as num?)?.toInt() ?? 0,
      lastError: raw['e'] as String?,
      failed: raw['x'] == true,
    );
  }
}

/// Положить фото/PDF в очередь. Возвращает запись очереди или null,
/// если не удалось сохранить файл.
///
/// [running] — запрос к Gemini, который уже идёт (кнопка «Распознать в фоне»
/// на экране распознавания): его ответ и будет использован, второй запрос
/// не отправляется.
Future<PendingScan?> enqueueScan(Uint8List bytes, String mime, {Future<ScanResult>? running}) async {
  try {
    final id = newId();
    final d = await photoDir();
    final isPdf = mime == 'application/pdf';
    final name = 'pending-$id.${isPdf ? 'pdf' : 'jpg'}';
    await File('${d.path}/$name').writeAsBytes(bytes, flush: true);
    final p = PendingScan(
      id: id,
      added: DateTime.now(),
      file: name,
      mime: isPdf ? 'application/pdf' : mime,
    );
    if (running != null) {
      // занимаем чек до того, как он попадёт в очередь, — иначе его
      // тут же возьмёт таймер очереди и отправит второй раз
      _inFlight.add(id);
      await _lock(id);
    }
    store.addPending(p);
    if (running != null) {
      unawaited(_scanOne(p, running: running, locked: true).then((stop) {
        if (!stop) processQueue();
      }));
    }
    return p;
  } catch (_) {
    return null;
  }
}

bool _running = false;
Timer? _timer;

/// Чеки, которые прямо сейчас распознаются в этом процессе.
final Set<String> _inFlight = {};

/// Пока приложение открыто — раз в 3 минуты пробуем разобрать очередь.
void startQueueTimer() {
  _timer?.cancel();
  _timer = Timer.periodic(const Duration(minutes: 3), (_) => processQueue());
  processQueue();
}

/// Сколько раз пробовать при таймаутах и перегрузке, прежде чем сдаться.
const kMaxScanAttempts = 5;

/// Распознаёт чеки из очереди по одному. Если нет интернета или кончился
/// лимит — останавливается (попробуем позже). Если не получилось с одним
/// чеком — переходит к следующему.
Future<void> processQueue({bool includeFailed = false}) async {
  if (_running || !store.loaded) return;
  if (store.apiKey.trim().isEmpty) return;
  _running = true;
  try {
    await store.mergeBackground();
    await store.refreshApproxRates();
    final done = await backgroundDoneIds();
    final list = store.pendingScans
        .where((p) => (includeFailed || !p.failed) && !done.contains(p.id) && !_inFlight.contains(p.id))
        .toList();
    for (final p in list) {
      if (!store.pendingScans.any((x) => x.id == p.id)) continue; // удалили, пока ждали
      if (includeFailed && p.failed) {
        p.failed = false;
        p.attempts = 0;
      }
      if (await _scanOne(p)) break;
    }
  } finally {
    _running = false;
  }
}

/// Распознаёт один чек из очереди. Возвращает true, если дальше пробовать
/// нет смысла (нет интернета или лимит запросов).
Future<bool> _scanOne(PendingScan p, {Future<ScanResult>? running, bool locked = false}) async {
  final file = File('${(await photoDir()).path}/${p.file}');
  if (!locked) {
    if (_inFlight.contains(p.id)) return false;
    if (!await file.exists()) {
      store.removePending(p.id);
      return false;
    }
    // этот чек уже распознаёт фон (или другая копия приложения)
    if (!await _lock(p.id)) return false;
    _inFlight.add(p.id);
  }
  bool stillQueued() => store.pendingScans.any((x) => x.id == p.id);
  try {
    final ScanResult res;
    if (running != null) {
      res = await running;
    } else {
      res = await scanReceipt(
        apiKey: store.apiKey,
        model: store.model,
        bytes: await file.readAsBytes(),
        mimeType: p.mime,
      );
    }
    if (!stillQueued()) return false; // чек удалили, пока ждали ответа
    if (res.items.isEmpty) {
      p.attempts++;
      p.failed = true;
      p.lastError = 'empty';
      store.touchPending();
      return false;
    }
    final r = Receipt(
      id: 'q-${p.id}',
      store: res.store,
      date: res.date ?? DateTime(p.added.year, p.added.month, p.added.day),
      items: res.items,
      cur: res.currency,
      rate: res.currency == baseCur ? 1 : 0,
      minutes: res.minutes,
      review: true,
      declared: res.total,
    );
    await store.finishPending(p, r, file);
    return false;
  } on GeminiException catch (e) {
    if (!stillQueued()) return false;
    p.attempts++;
    p.lastError = e.message;
    if (!e.retry) {
      p.failed = true;
    } else if (!e.blocksQueue && p.attempts >= kMaxScanAttempts) {
      p.failed = true;
      p.lastError = tr('Не получилось за {0} попыток: {1}', [p.attempts, e.message]);
    }
    store.touchPending();
    return e.blocksQueue;
  } catch (e) {
    if (!stillQueued()) return false;
    p.attempts++;
    p.lastError = tr('Неожиданная ошибка: {0}', [e]);
    if (p.attempts >= kMaxScanAttempts) p.failed = true;
    store.touchPending();
    return false;
  } finally {
    _inFlight.remove(p.id);
    await _unlock(p.id);
  }
}

// ---------- Замок: один чек распознаёт только кто-то один ----------

/// Занять чек. false — его уже распознаёт фон или окно приложения.
/// Замок старше 5 минут считается брошенным (процесс убили) и снимается.
Future<bool> _lock(String id) async {
  try {
    final f = File('${(await bgResultsDir()).path}/$id.lock');
    try {
      await f.create(exclusive: true);
      return true;
    } on FileSystemException {
      final age = DateTime.now().difference(await f.lastModified());
      if (age.inMinutes < 5) return false;
      await f.writeAsString(DateTime.now().toIso8601String(), flush: true);
      return true;
    }
  } catch (_) {
    return true; // папка недоступна — лучше распознать, чем застрять
  }
}

Future<void> _unlock(String id) async {
  try {
    final f = File('${(await bgResultsDir()).path}/$id.lock');
    if (await f.exists()) await f.delete();
  } catch (_) {}
}

// ---------- Фон ----------

Future<Directory> bgResultsDir() async {
  final d = Directory('${(await getApplicationSupportDirectory()).path}/bg_results');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

/// Какие чеки из очереди фон уже обработал (результат ещё не забран приложением).
Future<Set<String>> backgroundDoneIds() async {
  final out = <String>{};
  try {
    await for (final e in (await bgResultsDir()).list()) {
      final n = e.uri.pathSegments.last;
      if (n.endsWith('.json')) out.add(n.substring(0, n.length - 5));
    }
  } catch (_) {}
  return out;
}

Future<void> _writeResult(String pendingId, Map<String, dynamic> data) async {
  final d = await bgResultsDir();
  final tmp = File('${d.path}/$pendingId.tmp');
  await tmp.writeAsString(jsonEncode(data), flush: true);
  await tmp.rename('${d.path}/$pendingId.json');
}

/// Работа в фоне (приложение закрыто). Основной файл данных только читается,
/// результаты пишутся отдельными файлами — приложение заберёт их при открытии.
/// Возвращает success / retry / failure для Android WorkManager.
Future<String> runBackgroundQueue(MethodChannel ch) async {
  if (!await store.loadReadOnly()) return 'retry';
  appLang = resolveLang(store.lang);
  if (store.apiKey.trim().isEmpty) return 'success';
  final done = await backgroundDoneIds();
  var outcome = 'success';
  var recognized = 0;
  for (final p in store.pendingScans) {
    if (p.failed || done.contains(p.id)) continue;
    final file = File('${(await photoDir()).path}/${p.file}');
    if (!await file.exists()) continue;
    if (!await _lock(p.id)) continue; // этот чек сейчас распознаёт открытое приложение
    try {
      final bytes = await file.readAsBytes();
      final res = await scanReceipt(
        apiKey: store.apiKey,
        model: store.model,
        bytes: bytes,
        mimeType: p.mime,
      );
      if (res.items.isEmpty) {
        await _writeResult(p.id, {'ok': false, 'error': 'empty'});
        continue;
      }
      final r = Receipt(
        id: 'q-${p.id}',
        store: res.store,
        date: res.date ?? DateTime(p.added.year, p.added.month, p.added.day),
        items: res.items,
        cur: res.currency,
        rate: res.currency == baseCur ? 1 : 0,
        minutes: res.minutes,
        review: true,
        declared: res.total,
      );
      if (!r.isBase) {
        final (rate, approx) = await rateOrApprox(r.cur, r.date);
        r.rate = rate;
        r.rateApprox = approx;
      }
      r.photo = await savePhoto(r.id, bytes, p.mime);
      await _writeResult(p.id, {'ok': true, 'receipt': r.toJson()});
      recognized++;
    } on GeminiException catch (e) {
      if (e.blocksQueue) {
        outcome = 'retry';
        break;
      }
      if (e.retry) {
        // таймаут или перегрузка — этот чек попробуем позже, остальные — сейчас
        outcome = 'retry';
        continue;
      }
      await _writeResult(p.id, {'ok': false, 'error': e.message});
    } catch (_) {
      outcome = 'retry';
    } finally {
      await _unlock(p.id);
    }
  }
  if (recognized > 0) {
    try {
      await ch.invokeMethod<bool>('notify', {
        'id': 3,
        'title': tr('Распознано чеков: {0}', [recognized]),
        'text': tr('Откройте Spendbik и проверьте их.'),
      });
    } catch (_) {}
  }
  return outcome;
}

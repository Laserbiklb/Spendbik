import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'files.dart';
import 'format.dart';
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

/// Положить фото/PDF в очередь. Возвращает false, если не удалось сохранить файл.
Future<bool> enqueueScan(Uint8List bytes, String mime) async {
  try {
    final id = newId();
    final d = await photoDir();
    final isPdf = mime == 'application/pdf';
    final name = 'pending-$id.${isPdf ? 'pdf' : 'jpg'}';
    await File('${d.path}/$name').writeAsBytes(bytes, flush: true);
    store.addPending(PendingScan(
      id: id,
      added: DateTime.now(),
      file: name,
      mime: isPdf ? 'application/pdf' : mime,
    ));
    scheduleBackgroundScan();
    return true;
  } catch (_) {
    return false;
  }
}

bool _running = false;
Timer? _timer;

/// Пока приложение открыто — раз в 3 минуты пробуем разобрать очередь.
void startQueueTimer() {
  _timer?.cancel();
  _timer = Timer.periodic(const Duration(minutes: 3), (_) => processQueue());
  processQueue();
}

/// Распознаёт чеки из очереди по одному. Останавливается при первой
/// временной ошибке (нет сети, лимит) — попробуем позже.
Future<void> processQueue({bool includeFailed = false}) async {
  if (_running || !store.loaded) return;
  if (store.apiKey.trim().isEmpty) return;
  _running = true;
  try {
    await store.mergeBackground();
    final done = await backgroundDoneIds();
    final list = store.pendingScans
        .where((p) => (includeFailed || !p.failed) && !done.contains(p.id))
        .toList();
    for (final p in list) {
      final file = File('${(await photoDir()).path}/${p.file}');
      if (!await file.exists()) {
        store.removePending(p.id);
        continue;
      }
      try {
        final res = await scanReceipt(
          apiKey: store.apiKey,
          model: store.model,
          bytes: await file.readAsBytes(),
          mimeType: p.mime,
        );
        if (res.items.isEmpty) {
          p.attempts++;
          p.failed = true;
          p.lastError = 'empty';
          store.touchPending();
          continue;
        }
        final r = Receipt(
          id: 'q-${p.id}',
          store: res.store,
          date: res.date ?? DateTime(p.added.year, p.added.month, p.added.day),
          items: res.items,
          cur: res.currency,
          rate: res.currency == 'EUR' ? 1 : 0,
          minutes: res.minutes,
          review: true,
          declared: res.total,
        );
        await store.finishPending(p, r, file);
      } on GeminiException catch (e) {
        p.attempts++;
        p.lastError = e.message;
        if (!e.retry) p.failed = true;
        store.touchPending();
        if (e.retry) break; // сеть или лимит — дальше пробовать нет смысла
      }
    }
  } finally {
    _running = false;
  }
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
        rate: res.currency == 'EUR' ? 1 : 0,
        minutes: res.minutes,
        review: true,
        declared: res.total,
      );
      if (!r.isEur) r.rate = await fetchRateToEur(r.cur, r.date) ?? 0;
      r.photo = await savePhoto(r.id, bytes, p.mime);
      await _writeResult(p.id, {'ok': true, 'receipt': r.toJson()});
      recognized++;
    } on GeminiException catch (e) {
      if (e.retry) {
        outcome = 'retry';
        break;
      }
      await _writeResult(p.id, {'ok': false, 'error': e.message});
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

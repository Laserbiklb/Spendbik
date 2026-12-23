import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'bank.dart';

/// Файл чека: фото, скриншот или PDF.
class ReceiptFile {
  final Uint8List bytes;
  final String mime;
  ReceiptFile(this.bytes, this.mime);

  bool get isPdf => mime == 'application/pdf';
}

/// Форматы, которые понимает Gemini.
const Set<String> kSupportedMimes = {
  'application/pdf',
  'image/jpeg',
  'image/png',
  'image/webp',
  'image/heic',
  'image/heif',
};

/// Gemini принимает в одном запросе до ~20 МБ; с запасом на base64.
const int kMaxFileBytes = 14 * 1024 * 1024;

const MethodChannel _ch = MethodChannel('spendbik/files');

ReceiptFile? _fromMap(dynamic m) {
  if (m is! Map) return null;
  final b = m['bytes'];
  final mime = (m['mime'] ?? '').toString().toLowerCase();
  if (b is! Uint8List) return null;
  return ReceiptFile(b, mime == 'image/jpg' ? 'image/jpeg' : mime);
}

/// Системный выбор файла (PDF или картинка). null — пользователь передумал.
Future<ReceiptFile?> pickReceiptFile() async =>
    _fromMap(await _ch.invokeMethod<dynamic>('pickFile'));

/// Выбор CSV-выписки банка.
Future<ReceiptFile?> pickCsvFile() async => _fromMap(await _ch.invokeMethod<dynamic>(
      'pickFile',
      {
        'mimes': [
          'application/pdf',
          'text/csv',
          'text/comma-separated-values',
          'application/csv',
          'application/vnd.ms-excel',
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          'text/plain',
          'application/octet-stream',
        ],
      },
    ));

/// Похоже на CSV-выписку (по типу файла или по имени столбцов).
bool looksLikeCsv(ReceiptFile f) {
  if (f.mime.contains('csv') ||
      f.mime.contains('comma-separated') ||
      f.mime.contains('ms-excel') ||
      f.mime.contains('spreadsheetml')) {
    return true;
  }
  if (f.mime.startsWith('text/') || f.mime == 'application/octet-stream') {
    if (isXlsx(f.bytes)) return true;
    final head = decodeCsv(Uint8List.fromList(f.bytes.take(600).toList())).toLowerCase();
    return head.contains('betrag') ||
        head.contains('amount') ||
        head.contains('buchungstag') ||
        head.contains('сума') ||
        head.contains('сумма');
  }
  return false;
}

/// Файл, присланный через «Поделиться», если он есть (забирается один раз).
Future<ReceiptFile?> takeSharedFile() async {
  try {
    return _fromMap(await _ch.invokeMethod<dynamic>('takeShared'));
  } catch (_) {
    return null;
  }
}

/// Вызывается, когда в уже открытое приложение прислали файл через «Поделиться».
void onSharedFile(void Function() handler) {
  _ch.setMethodCallHandler((call) async {
    if (call.method == 'shared') handler();
    return null;
  });
}

/// Уменьшает фото до maxSide по длинной стороне (JPEG). null — не удалось.
/// Работает и в окне приложения, и в фоновом распознавании (там свой канал).
Future<Uint8List?> compressJpeg(Uint8List bytes, {int maxSide = 1600, int quality = 80}) async {
  final args = {'bytes': bytes, 'maxSide': maxSide, 'quality': quality};
  try {
    return await _ch.invokeMethod<Uint8List>('compressJpeg', args);
  } on MissingPluginException {
    try {
      return await const MethodChannel('spendbik/bg').invokeMethod<Uint8List>('compressJpeg', args);
    } catch (_) {
      return null;
    }
  } catch (_) {
    return null;
  }
}

/// Открыть файл (например, PDF) во внешнем приложении.
Future<bool> openFileExternal(String path, String mime) async {
  try {
    return await _ch.invokeMethod<bool>('openFile', {'path': path, 'mime': mime}) ?? false;
  } catch (_) {
    return false;
  }
}

/// Android 13+: спросить разрешение на уведомления (один раз).
Future<void> requestNotificationPermission() async {
  try {
    await _ch.invokeMethod<bool>('requestNotifications');
  } catch (_) {}
}

/// Запланировать уведомление в трее. Повторный вызов с тем же id заменяет его.
///
/// [repeatDays] > 0 — после показа Android сам поставит следующее уведомление
/// через столько дней с текстом [repeatTitle]/[repeatText] (если приложение
/// так и не откроют и не пересчитают точный текст).
Future<void> scheduleNotification(int id, String title, String text, DateTime at,
    {int repeatDays = 0, String? repeatTitle, String? repeatText}) async {
  try {
    await _ch.invokeMethod<bool>('schedule', {
      'id': id,
      'title': title,
      'text': text,
      'at': at.millisecondsSinceEpoch,
      'repeatDays': repeatDays,
      if (repeatTitle != null) 'repeatTitle': repeatTitle,
      if (repeatText != null) 'repeatText': repeatText,
    });
  } catch (_) {}
}

/// Попросить Android распознать очередь в фоне, когда появится интернет.
Future<void> scheduleBackgroundScan() async {
  try {
    await _ch.invokeMethod<bool>('scheduleBackgroundScan');
  } catch (_) {}
}

Future<void> cancelNotification(int id) async {
  try {
    await _ch.invokeMethod<bool>('cancel', {'id': id});
  } catch (_) {}
}

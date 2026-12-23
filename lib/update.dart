import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Версия этой сборки. Должна совпадать с version в pubspec.yaml
/// (GitHub Actions проверяет это при сборке).
const String kAppVersion = '1.9.0';

const String kRepo = 'Laserbiklb/Spendbik';
const String kReleasesUrl = 'https://github.com/$kRepo/releases/latest';

/// Что нового в каждой версии (строки переводятся через tr).
const List<(String, List<String>)> kChangelog = [
  ('1.9.0', [
    'Статистика: изменения к прошлому месяцу — только по повседневным тратам, а крупные разовые покупки (врач, мебель, техника) — отдельным списком.',
    '«Где можно сэкономить»: частые мелкие траты в пересчёте на год, разница цен только на одни и те же товары из чеков и подорожания по товарам, которые вы берёте регулярно.',
    'В магазинах — только настоящие чеки, без «Вручную» и строк выписки; время суток показывается одной строкой, если что-то выделяется.',
  ]),
  ('1.8.0', [
    'Траты из банковских выписок теперь стоят в день покупки и с её временем, а не в день, когда банк провёл платёж. Старые траты поправлены сами.',
    'Выписки за пересекающиеся периоды больше не дают двойников, а новая покупка той же цены не прячется за уже найденным чеком.',
    'Очередь чеков надёжнее: удалённый чек не возвращается, один чек не отправляется в Gemini дважды, неудачное фото не задерживает остальные.',
    'Без интернета чек в другой валюте получает примерный курс, а не ноль; точный подставится сам.',
    'Сводки магазинов и групп открываются за тот месяц, из которого их открыли, а текущий месяц сравнивается с теми же днями прошлого.',
    'Фото чеков сохраняются ровно, «Поделиться» больше не открывает второе окно, длинные надписи не обрезаются, исправлены переводы.',
  ]),
  ('1.7.0', [
    'Обновление скачивается в фоне: после «Установить» приложение можно свернуть, а когда файл скачается, откроется установщик или придёт уведомление.',
  ]),
  ('1.6.0', [
    'Пока чек читается, его можно отправить в фон кнопкой «Распознать в фоне» и сразу снимать следующий.',
  ]),
  ('1.5.1', [
    'Исправлено: после версии 1.4.0 Gemini отклонял чеки с ошибкой 400.',
  ]),
  ('1.5.0', [
    'Нажатия теперь открывают сводки: итоги недели и дня со сравнением, магазин (как часто ходите, что там дешевле или дороже), день недели и время суток (чем они отличаются).',
    'У групп и категорий — этот месяц против прошлого и среднего, прогноз до конца месяца, подкатегории; у товара — как часто покупаете и как менялась цена.',
  ]),
  ('1.4.0', [
    'Цена за кг или литр: «Где дешевле» сравнивает магазины по ней, а у категорий есть сравнение товаров от самого дешёвого.',
    'Gemini теперь записывает вес или объём каждой позиции, вес из названия («500G», «2L») читается и у старых чеков.',
  ]),
  ('1.3.0', [
    'Почти все карточки теперь нажимаются: месяц, день на графике, группы трат, магазины, самые большие траты, подсказки, дни недели и время суток.',
    'Новый экран со списком чеков: за день, неделю, месяц или по магазину, с итогом сверху.',
  ]),
  ('1.2.1', [
    'Исправлено: Gemini иногда ставил чеку прошлый год, и чек пропадал из трат. Такие чеки уже исправлены.',
  ]),
  ('1.2.0', [
    'Spendbik сам проверяет обновления и ставит новую версию в пару нажатий.',
    'После обновления показывает, что изменилось.',
  ]),
  ('1.1.0', [
    'Украинский язык интерфейса.',
    'Основная валюта — гривна или евро; чеки в евро, гривнах, злотых и долларах пересчитываются по курсу на дату покупки.',
    'Распознавание чеков украинских магазинов: АТБ, Сільпо, Novus, Фора и других.',
    'Импорт выписок Монобанка и ПриватБанка (CSV, Excel, PDF).',
  ]),
];

/// 1.10.0 > 1.9.3. Возвращает <0, 0, >0.
int compareVersions(String a, String b) {
  List<int> parse(String v) => v
      .replaceFirst(RegExp(r'^[vV]'), '')
      .split(RegExp(r'[.+-]'))
      .take(3)
      .map((p) => int.tryParse(p) ?? 0)
      .toList();
  final x = parse(a), y = parse(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

/// Записи «Что нового» новее версии [seen], от новой к старой.
List<(String, List<String>)> changesSince(String seen) =>
    [for (final e in kChangelog) if (compareVersions(e.$1, seen) > 0 && compareVersions(e.$1, kAppVersion) <= 0) e];

class UpdateInfo {
  final String version;
  final String apkUrl;
  final int size;
  UpdateInfo(this.version, this.apkUrl, this.size);
}

/// Последняя версия на GitHub, если она новее установленной. null — обновлений нет.
/// Бросает исключение, если GitHub недоступен.
Future<UpdateInfo?> fetchUpdate() async {
  final res = await http.get(
    Uri.parse('https://api.github.com/repos/$kRepo/releases/latest'),
    headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'Spendbik/$kAppVersion'},
  ).timeout(const Duration(seconds: 15));
  if (res.statusCode == 404) return null;
  if (res.statusCode != 200) throw HttpException('GitHub ${res.statusCode}');
  final j = jsonDecode(utf8.decode(res.bodyBytes));
  if (j is! Map) return null;
  final tag = (j['tag_name'] ?? '').toString();
  if (tag.isEmpty || compareVersions(tag, kAppVersion) <= 0) return null;
  final assets = j['assets'];
  if (assets is! List) return null;
  for (final a in assets) {
    if (a is! Map) continue;
    final name = (a['name'] ?? '').toString().toLowerCase();
    if (!name.endsWith('.apk')) continue;
    return UpdateInfo(
      tag.replaceFirst(RegExp(r'^[vV]'), ''),
      (a['browser_download_url'] ?? '').toString(),
      (a['size'] as num?)?.toInt() ?? 0,
    );
  }
  return null;
}

Future<Directory> _updatesDir() async {
  final d = Directory('${(await getApplicationSupportDirectory()).path}/updates');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

/// Скачивает APK. [onProgress] получает долю от 0 до 1 (или -1, если размер неизвестен).
Future<File> downloadUpdate(UpdateInfo u, void Function(double) onProgress) async {
  final dir = await _updatesDir();
  final file = File('${dir.path}/Spendbik-${u.version}.apk');
  final client = http.Client();
  try {
    final res = await client.send(http.Request('GET', Uri.parse(u.apkUrl))
      ..headers['User-Agent'] = 'Spendbik/$kAppVersion');
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    final total = res.contentLength ?? u.size;
    final sink = file.openWrite();
    var got = 0;
    try {
      await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
        sink.add(chunk);
        got += chunk.length;
        onProgress(total > 0 ? got / total : -1);
      }
    } finally {
      await sink.close();
    }
    if (total > 0 && got < total) throw const HttpException('incomplete');
    return file;
  } finally {
    client.close();
  }
}

const MethodChannel _ch = MethodChannel('spendbik/files');

/// Открывает установщик Android. 'ok' — установщик открыт,
/// 'permission' — сначала нужно разрешить установку из Spendbik (открыты настройки).
Future<String> installApk(File f) async =>
    await _ch.invokeMethod<String>('installApk', {'path': f.path}) ?? 'error';

/// Скачать обновление системным загрузчиком Android: прогресс в шторке, приложение
/// можно свернуть, по окончании откроется установщик (или придёт уведомление).
/// 'ok' — загрузка началась, 'permission' — открыты настройки разрешения, 'error' — не вышло.
Future<String> startUpdateDownload(UpdateInfo u, {
  required String title,
  required String doneTitle,
  required String doneText,
  required String failText,
}) async {
  try {
    return await _ch.invokeMethod<String>('startUpdateDownload', {
          'url': u.apkUrl,
          'version': u.version,
          'title': title,
          'doneTitle': doneTitle,
          'doneText': doneText,
          'failText': failText,
        }) ??
        'error';
  } catch (_) {
    return 'error';
  }
}

/// Удаляет скачанные APK (после того как обновление установлено).
Future<void> cleanupUpdates() async {
  try {
    final d = Directory('${(await getApplicationSupportDirectory()).path}/updates');
    if (await d.exists()) await d.delete(recursive: true);
  } catch (_) {}
}

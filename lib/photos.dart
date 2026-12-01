import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'files.dart';
import 'models.dart';
import 'store.dart';

/// Фото и PDF чеков лежат во внутренней папке приложения: files/receipts.
/// Сама трата хранится всегда, а файл удаляется после срока хранения.

Directory? _dir;

Future<Directory> photoDir() async {
  final d = _dir ??
      Directory('${(await getApplicationSupportDirectory()).path}/receipts');
  _dir = d;
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

String photoMime(String name) =>
    name.toLowerCase().endsWith('.pdf') ? 'application/pdf' : 'image/jpeg';

/// Сохраняет файл чека и возвращает имя файла (или null, если хранить не нужно).
Future<String?> savePhoto(String receiptId, Uint8List bytes, String mime) async {
  if (store.photoMode == '0') return null;
  try {
    final d = await photoDir();
    if (mime == 'application/pdf') {
      final name = '$receiptId.pdf';
      await File('${d.path}/$name').writeAsBytes(bytes, flush: true);
      return name;
    }
    // Картинку сжимаем: ~1600 px по длинной стороне хватает, чтобы прочитать чек.
    final small = await compressJpeg(bytes) ?? bytes;
    final name = '$receiptId.jpg';
    await File('${d.path}/$name').writeAsBytes(small, flush: true);
    return name;
  } catch (_) {
    return null;
  }
}

Future<File?> photoFile(String? name) async {
  if (name == null) return null;
  final f = File('${(await photoDir()).path}/$name');
  return await f.exists() ? f : null;
}

void deletePhotoFile(String? name) {
  if (name == null) return;
  photoDir().then((d) {
    final f = File('${d.path}/$name');
    f.exists().then((e) {
      if (e) f.delete();
    });
  }).catchError((_) {});
}

// ---------- Срок хранения ----------

/// Категории, где фото нужно для гарантии (2 года в Германии).
const Set<String> _warrantyGroups = {'tech'};
const Set<String> _warrantyCats = {
  'home_furniture',
  'home_tools',
  'home_kitchen',
  'home_light',
  'hl_optics',
  'fun_toys',
  'cl_sport',
};

/// Категории, где фото может понадобиться для налоговой декларации.
const Set<String> _taxCats = {
  'hs_rent',
  'hs_utils',
  'hs_power',
  'hs_insurance',
  'hs_bank',
  'hl_doctor',
  'hl_meds',
  'oth_edu',
  'oth_office',
  'oth_fees',
  'oth_charity',
  'fun_books',
  'tr_train',
  'tr_public',
  'tr_flight',
  'tech_phone',
  'tech_internet',
};

/// Сколько месяцев хранить фото этого чека в режиме «Автоматически»:
/// продукты и кафе — 1 месяц, одежда и заказы с доставкой — 3 (возврат),
/// счета и учёба — 18 (налоговая декларация), техника и дорогие вещи — 24 (гарантия).
int autoRetentionMonths(Receipt r) {
  var m = 1;
  for (final it in r.items) {
    final cat = catById(it.cat);
    var k = 1;
    if (_warrantyGroups.contains(cat.groupId) || _warrantyCats.contains(cat.id)) {
      k = 24;
    } else if (_taxCats.contains(cat.id)) {
      k = 18;
    } else if (cat.groupId == 'clothes' || cat.id == 'oth_post' || cat.id == 'oth_gifts') {
      k = 3;
    }
    // Дорогая вещь (от ~100 €) — скорее всего с гарантией.
    if (it.sum * r.rate >= eurApprox(100) && k < 24) k = 24;
    if (k > m) m = k;
  }
  return m;
}

/// Срок хранения в месяцах по текущей настройке (0 — не хранить).
int retentionMonths(Receipt r) {
  final mode = store.photoMode;
  if (mode == 'auto') return autoRetentionMonths(r);
  return int.tryParse(mode) ?? 1;
}

/// Когда фото удалится (null — хранится всегда).
DateTime? photoExpires(Receipt r) {
  if (r.keepPhoto) return null;
  final m = retentionMonths(r);
  return DateTime(r.date.year, r.date.month + m, r.date.day);
}

/// Удаляет фото, срок которых вышел. Вызывается при запуске.
Future<void> cleanupPhotos() async {
  final now = DateTime.now();
  var changed = false;
  for (final r in store.receipts) {
    if (r.photo == null || r.keepPhoto) continue;
    final exp = photoExpires(r);
    if (exp != null && now.isAfter(exp)) {
      deletePhotoFile(r.photo);
      r.photo = null;
      changed = true;
    }
  }
  if (changed) store.touch();
}

/// Сколько места занимают фото: (количество, байты).
Future<(int, int)> photoUsage() async {
  try {
    final d = await photoDir();
    var n = 0;
    var bytes = 0;
    await for (final e in d.list()) {
      if (e is File) {
        n++;
        bytes += await e.length();
      }
    }
    return (n, bytes);
  } catch (_) {
    return (0, 0);
  }
}

/// Удалить все фото (траты остаются).
Future<void> deleteAllPhotos() async {
  for (final r in store.receipts) {
    if (r.photo != null) {
      deletePhotoFile(r.photo);
      r.photo = null;
    }
  }
  store.touch();
}

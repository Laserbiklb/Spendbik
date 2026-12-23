import 'dart:async';

import 'files.dart';
import 'format.dart';
import 'i18n.dart';
import 'models.dart';
import 'stats.dart';
import 'store.dart';

/// Уведомления в трее: «Итог недели» (воскресенье 19:00) и «Итоги года» (1 января).
/// Текст считается заранее и обновляется при каждом изменении данных.

const int kWeeklyId = 1;
const int kWrappedId = 2;

Timer? _debounce;

/// Пересчитать и перепланировать уведомления (с небольшой задержкой).
void updateNotificationsSoon() {
  _debounce?.cancel();
  _debounce = Timer(const Duration(seconds: 2), updateNotifications);
}

/// Ближайшее воскресенье 19:00 в будущем.
DateTime nextWeeklyTime([DateTime? from]) {
  final now = from ?? DateTime.now();
  final days = (7 - now.weekday) % 7;
  var t = DateTime(now.year, now.month, now.day + days, 19);
  if (!t.isAfter(now)) t = DateTime(t.year, t.month, t.day + 7, 19);
  return t;
}

/// Текст итога недели: (заголовок, текст).
(String, String) weeklyText(WeekStats w) {
  if (w.total <= 0.005) {
    return (tr('Итог недели'), tr('На этой неделе трат не записано.'));
  }
  final title = tr('Итог недели: {0} €', [money(w.total)]);
  final parts = <String>[];
  if (w.topGroup != null) {
    parts.add(tr('Больше всего — {0}: {1} €.',
        [groupById(w.topGroup!).name.toLowerCase(), money(w.topGroupSum)]));
  }
  if (w.prevTotal > 0.005) {
    final pct = (w.total - w.prevTotal) / w.prevTotal * 100;
    parts.add(tr('К прошлой неделе: {0}%.',
        ['${pct >= 0 ? '+' : '−'}${pct.abs().round()}']));
  }
  parts.add(tr('Чеков: {0}.', [w.receipts]));
  return (title, parts.join(' '));
}

Future<void> updateNotifications() async {
  if (!store.loaded) return;
  // Итог недели
  if (store.weeklyNotif) {
    final at = nextWeeklyTime();
    final w = computeWeek(store.receipts, mondayOf(at));
    final (title, text) = weeklyText(w);
    await scheduleNotification(kWeeklyId, title, text, at,
        repeatDays: 7,
        repeatTitle: tr('Итог недели готов'),
        repeatText: tr('Откройте Spendbik, чтобы посмотреть, сколько потрачено за неделю.'));
  } else {
    await cancelNotification(kWeeklyId);
  }
  // Итоги года — 1 января в 11:00
  final now = DateTime.now();
  if (yearHasData(store.receipts, now.year)) {
    await scheduleNotification(
      kWrappedId,
      tr('Итоги {0} года готовы 🎉', [now.year]),
      tr('Сколько потрачено за год, любимый магазин и самая дорогая покупка — откройте Spendbik.'),
      DateTime(now.year + 1, 1, 1, 11),
    );
  }
}

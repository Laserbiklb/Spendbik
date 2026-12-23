import 'dart:math' as math;

import 'analysis.dart' show firstSpendDay;
import 'format.dart';
import 'models.dart';
import 'i18n.dart';

DateTime monthOf(DateTime d) => DateTime(d.year, d.month);

int daysIn(DateTime m) => DateTime(m.year, m.month + 1, 0).day;

bool sameMonth(DateTime a, DateTime b) => a.year == b.year && a.month == b.month;

class NamedSum {
  final String name;
  final double sum;
  final int count;

  /// Нормализованный ключ (магазина или товара); null — сводная строка «Остальные».
  final String? key;
  NamedSum(this.name, this.sum, this.count, [this.key]);
}

class MonthStats {
  double total = 0;
  int receiptCount = 0;
  List<double> daily = [];
  /// Подкатегории: id подкатегории → сумма.
  Map<String, double> byCat = {};

  /// Группы: id группы → сумма.
  Map<String, double> byGroup = {};
  List<NamedSum> stores = [];
  List<NamedSum> topItems = [];
}

MonthStats computeMonth(List<Receipt> all, DateTime month) {
  final s = MonthStats();
  s.daily = List<double>.filled(daysIn(month), 0);

  final storeSum = <String, double>{};
  final storeCnt = <String, int>{};
  final storeName = <String, String>{};
  final itemSum = <String, double>{};
  final itemCnt = <String, int>{};
  final itemName = <String, String>{};

  for (final r in all) {
    if (!sameMonth(r.date, month)) continue;
    s.receiptCount++;
    final sk = storeKey(r.store);
    storeName.putIfAbsent(sk, () => storeTitle(r.store));
    storeCnt[sk] = (storeCnt[sk] ?? 0) + 1;
    for (final it in r.items) {
      final eur = it.sum * r.rate; // статистика всегда в евро
      s.total += eur;
      s.daily[r.date.day - 1] += eur;
      s.byCat[it.cat] = (s.byCat[it.cat] ?? 0) + eur;
      final g = catById(it.cat).groupId;
      s.byGroup[g] = (s.byGroup[g] ?? 0) + eur;
      storeSum[sk] = (storeSum[sk] ?? 0) + eur;
      final ik = it.key;
      if (ik.isEmpty || it.cat == 'oth_pfand') continue; // залог — не покупка
      itemName[ik] = it.name;
      itemSum[ik] = (itemSum[ik] ?? 0) + eur;
      itemCnt[ik] = (itemCnt[ik] ?? 0) + 1;
    }
  }

  final storeList = <NamedSum>[];
  storeSum.forEach((k, v) {
    storeList.add(NamedSum(storeName[k] ?? k, v, storeCnt[k] ?? 0, k));
  });
  storeList.sort((a, b) => b.sum.compareTo(a.sum));
  if (storeList.length > 5) {
    var rest = 0.0;
    var restCnt = 0;
    for (var i = 4; i < storeList.length; i++) {
      rest += storeList[i].sum;
      restCnt += storeList[i].count;
    }
    s.stores = [...storeList.sublist(0, 4), NamedSum(tr('Остальные'), rest, restCnt)];
  } else {
    s.stores = storeList;
  }

  final itemList = <NamedSum>[];
  itemSum.forEach((k, v) {
    if (v > 0) itemList.add(NamedSum(itemName[k] ?? k, v, itemCnt[k] ?? 0, k));
  });
  itemList.sort((a, b) => b.sum.compareTo(a.sum));
  s.topItems = itemList.take(5).toList();
  return s;
}

double _totalThrough(List<Receipt> all, DateTime month, int day) {
  var t = 0.0;
  for (final r in all) {
    if (sameMonth(r.date, month) && r.date.day <= day) t += r.totalBase;
  }
  return t;
}

/// Изменение трат в процентах к прошлому месяцу за тот же период.
double? deltaPct(List<Receipt> all, DateTime month) {
  final now = DateTime.now();
  final cutoff = sameMonth(month, now) ? now.day : daysIn(month);
  final prev = DateTime(month.year, month.month - 1);
  final prevCut = math.min(cutoff, daysIn(prev));
  final cur = _totalThrough(all, month, cutoff);
  final old = _totalThrough(all, prev, prevCut);
  if (old <= 0.5) return null;
  return (cur - old) / old * 100;
}

// ---------------------------------------------------------------------------
// Подсказки по экономии
// ---------------------------------------------------------------------------

class Insight {
  final String title;
  final String text;
  final String badge;
  final bool good;

  /// Куда ведёт нажатие: группа или товар (нормализованный ключ и название).
  final String? groupId;
  final String? productKey;
  final String? productName;
  Insight(this.title, this.text, this.badge, this.good,
      {this.groupId, this.productKey, this.productName});
}

class _P {
  final double unit;
  final double qty;
  final DateTime date;
  _P(this.unit, this.qty, this.date);
}

class _Cmp {
  final String key;
  final String name;
  final String bestStore;
  final double bestAvg;
  final String worstStore;
  final double worstAvg;
  final int worstCount;
  final double saving;
  _Cmp(this.key, this.name, this.bestStore, this.bestAvg, this.worstStore, this.worstAvg,
      this.worstCount, this.saving);
}

class _Up {
  final String key;
  final String name;
  final String store;
  final double first;
  final double last;
  final double pct;
  _Up(this.key, this.name, this.store, this.first, this.last, this.pct);
}

List<Insight> buildInsights(List<Receipt> all, DateTime month) {
  final out = <Insight>[];
  final monthEnd =
      DateTime(month.year, month.month, daysIn(month), 23, 59, 59);

  // 1. Привычные необязательные траты: еда вне дома, сладкое, алкоголь.
  const habitGroups = ['eatout', 'sweets', 'alcohol'];
  for (final gid in habitGroups) {
    var cnt = 0;
    var sum = 0.0;
    final subSum = <String, double>{};
    for (final r in all) {
      if (!sameMonth(r.date, month)) continue;
      for (final it in r.items) {
        if (it.sum <= 0) continue;
        final cat = catById(it.cat);
        if (cat.groupId != gid || cat.id == 'oth_pfand') continue;
        final eur = it.sum * r.rate;
        cnt++;
        sum += eur;
        subSum[cat.id] = (subSum[cat.id] ?? 0) + eur;
      }
    }
    if (cnt >= 4 && sum >= 10) {
      final half = sum / 2;
      final top = subSum.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final topText = top
          .take(2)
          .map((e) => '${catById(e.key).name.toLowerCase()} ${money(e.value)} $baseSym')
          .join(', ');
      out.add(Insight(
        groupById(gid).name,
        tr('Покупок за месяц: {0}, на {1} € (больше всего: {2}). Если сократить вдвое, останется около {3} €.', [cnt, money(sum), topText, money(half)]),
        '−${money(half)} $baseSym',
        true,
        groupId: gid,
      ));
    }
  }

  // Данные по товарам за последние 180 дней.
  final from180 = addDays(monthEnd, -180);
  final from90 = addDays(monthEnd, -90);
  final data = <String, Map<String, List<_P>>>{};
  final names = <String, String>{};
  final storeNames = <String, String>{};
  for (final r in all) {
    if (r.date.isAfter(monthEnd) || r.date.isBefore(from180)) continue;
    final sk = storeKey(r.store);
    if (sk.isEmpty) continue;
    storeNames.putIfAbsent(sk, () => r.store.trim());
    for (final it in r.items) {
      if (it.sum <= 0 || it.qty <= 0) continue;
      final k = it.key;
      if (k.length < 3) continue;
      names[k] = it.name;
      data
          .putIfAbsent(k, () => <String, List<_P>>{})
          .putIfAbsent(sk, () => <_P>[])
          .add(_P(it.sum * r.rate / it.qty, it.qty, r.date));
    }
  }

  // 2. Один и тот же товар дешевле в другом магазине (последние 90 дней).
  final cmps = <_Cmp>[];
  for (final e in data.entries) {
    final avg = <String, double>{};
    final qtys = <String, double>{};
    final counts = <String, int>{};
    for (final se in e.value.entries) {
      var q = 0.0;
      var s = 0.0;
      var n = 0;
      for (final p in se.value) {
        if (p.date.isBefore(from90)) continue;
        q += p.qty;
        s += p.unit * p.qty;
        n++;
      }
      if (q > 0) {
        avg[se.key] = s / q;
        qtys[se.key] = q;
        counts[se.key] = n;
      }
    }
    if (avg.length < 2) continue;
    String? best;
    for (final a in avg.entries) {
      if (best == null || a.value < avg[best]!) best = a.key;
    }
    if (best == null) continue;
    final bestAvg = avg[best]!;
    String? worst;
    var worstSaving = 0.0;
    for (final a in avg.entries) {
      if (a.key == best) continue;
      if (a.value <= bestAvg * 1.05) continue;
      final saving = (a.value - bestAvg) * (qtys[a.key] ?? 1);
      if (saving > worstSaving) {
        worstSaving = saving;
        worst = a.key;
      }
    }
    if (worst == null || worstSaving < 0.3) continue;
    cmps.add(_Cmp(
      e.key,
      names[e.key] ?? e.key,
      storeNames[best] ?? best,
      bestAvg,
      storeNames[worst] ?? worst,
      avg[worst]!,
      counts[worst] ?? 0,
      worstSaving,
    ));
  }
  cmps.sort((a, b) => b.saving.compareTo(a.saving));
  for (final c in cmps.take(2)) {
    out.add(Insight(
      tr('«{0}» дешевле в {1}', [c.name, c.bestStore]),
      tr('{0} ≈ {1} €, {2} ≈ {3} € за единицу. Покупок в {4}: {5}.', [c.bestStore, money(c.bestAvg), c.worstStore, money(c.worstAvg), c.worstStore, c.worstCount]),
      '−${money(c.saving)} $baseSym',
      true,
      productKey: c.key,
      productName: c.name,
    ));
  }

  // 3. Выросла цена в том же магазине.
  final ups = <_Up>[];
  for (final e in data.entries) {
    for (final se in e.value.entries) {
      final list = List<_P>.from(se.value);
      if (list.length < 2) continue;
      list.sort((a, b) => a.date.compareTo(b.date));
      final first = list.first;
      final last = list.last;
      if (!last.date.isAfter(first.date)) continue;
      if (last.unit >= first.unit * 1.10 && last.unit - first.unit >= 0.10) {
        ups.add(_Up(
          e.key,
          names[e.key] ?? e.key,
          storeNames[se.key] ?? se.key,
          first.unit,
          last.unit,
          (last.unit - first.unit) / first.unit * 100,
        ));
      }
    }
  }
  ups.sort((a, b) => b.pct.compareTo(a.pct));
  for (final u in ups.take(2)) {
    out.add(Insight(
      tr('Выросла цена: {0}', [u.name]),
      tr('В {0}: {1} € → {2} € (+{3}%).', [u.store, money(u.first), money(u.last), u.pct.round()]),
      '+${money(u.last - u.first)} $baseSym',
      false,
      productKey: u.key,
      productName: u.name,
    ));
  }

  return out.take(4).toList();
}

// ---------- Год, дни недели, время суток ----------

/// Траты по группам за 12 месяцев, заканчивая month (последний элемент — month).
class YearStats {
  final List<DateTime> months;
  final List<Map<String, double>> byGroup;
  YearStats(this.months, this.byGroup);
}

YearStats computeYear(List<Receipt> all, DateTime month) {
  final months = [for (var i = 11; i >= 0; i--) DateTime(month.year, month.month - i)];
  final data = [for (var i = 0; i < 12; i++) <String, double>{}];
  for (final r in all) {
    final idx = 11 - ((month.year - r.date.year) * 12 + month.month - r.date.month);
    if (idx < 0 || idx > 11) continue;
    for (final it in r.items) {
      final g = catById(it.cat).groupId;
      data[idx][g] = (data[idx][g] ?? 0) + it.sum * r.rate;
    }
  }
  return YearStats(months, data);
}

/// Привычки за 3 месяца до конца выбранного месяца.
class Patterns {
  final DateTime from;
  final DateTime to;

  /// Средняя трата за один такой день недели (Пн = 0).
  final List<double> weekdayAvg;

  /// Группа, на которую больше всего уходит в этот день недели.
  final List<String?> weekdayTopGroup;

  /// Утро, день, вечер, ночь — суммы.
  final List<double> dayparts;
  final int withTime;
  final int withoutTime;

  Patterns(this.from, this.to, this.weekdayAvg, this.weekdayTopGroup, this.dayparts,
      this.withTime, this.withoutTime);
}

const List<String> kDayparts = ['Утро', 'День', 'Вечер', 'Ночь'];
const List<String> kDaypartHints = ['5–11', '11–17', '17–22', '22–5'];

/// «Когда» для фраз: «обычно утром».
const List<String> kDaypartAdverbs = ['утром', 'днём', 'вечером', 'ночью'];

int daypartOf(int minutes) {
  final h = minutes ~/ 60;
  if (h >= 5 && h < 11) return 0;
  if (h >= 11 && h < 17) return 1;
  if (h >= 17 && h < 22) return 2;
  return 3;
}

Patterns computePatterns(List<Receipt> all, DateTime month) {
  final now = DateTime.now();
  var to = DateTime(month.year, month.month, daysIn(month));
  final today = DateTime(now.year, now.month, now.day);
  if (to.isAfter(today)) to = today;
  var from = DateTime(month.year, month.month - 2, 1);
  // учёт начался позже — дни недели считаем только с его начала
  final first = firstSpendDay(all);
  if (first != null && first.isAfter(from)) from = first;

  final wdSum = List<double>.filled(7, 0);
  final wdGroups = [for (var i = 0; i < 7; i++) <String, double>{}];
  final parts = List<double>.filled(4, 0);
  var withTime = 0;
  var withoutTime = 0;

  for (final r in all) {
    if (r.date.isBefore(from) || r.date.isAfter(to)) continue;
    if (r.source == 'recurring') continue; // аренда и подписки не привычка дня
    final wd = r.date.weekday - 1;
    final eur = r.totalBase;
    wdSum[wd] += eur;
    for (final it in r.items) {
      final g = catById(it.cat).groupId;
      wdGroups[wd][g] = (wdGroups[wd][g] ?? 0) + it.sum * r.rate;
    }
    final m = r.minutes;
    if (m == null) {
      withoutTime++;
    } else {
      withTime++;
      parts[daypartOf(m)] += eur;
    }
  }

  // Сколько раз каждый день недели встречается в периоде
  final wdCount = List<int>.filled(7, 0);
  for (var d = from; !d.isAfter(to); d = DateTime(d.year, d.month, d.day + 1)) {
    wdCount[d.weekday - 1]++;
  }
  final avg = [
    for (var i = 0; i < 7; i++) wdCount[i] > 0 ? wdSum[i] / wdCount[i] : 0.0,
  ];
  final top = <String?>[];
  for (final g in wdGroups) {
    String? best;
    var bestV = 0.0;
    g.forEach((k, v) {
      if (v > bestV) {
        bestV = v;
        best = k;
      }
    });
    top.add(best);
  }
  return Patterns(from, to, avg, top, parts, withTime, withoutTime);
}

/// Изменение подкатегории к прошлому месяцу.
class CatChange {
  final String cat;
  final double before;
  final double now;
  CatChange(this.cat, this.before, this.now);
  double get diff => now - before;
}

List<CatChange> catChanges(MonthStats cur, MonthStats prev) {
  final keys = {...cur.byCat.keys, ...prev.byCat.keys};
  final out = <CatChange>[];
  for (final k in keys) {
    final a = prev.byCat[k] ?? 0;
    final b = cur.byCat[k] ?? 0;
    if ((b - a).abs() < 1) continue;
    out.add(CatChange(k, a, b));
  }
  out.sort((x, y) => y.diff.abs().compareTo(x.diff.abs()));
  return out;
}

/// Процент изменения; null — раньше трат не было.
double? pctChange(double before, double now) {
  if (before.abs() < 0.005) return now.abs() < 0.005 ? 0 : null;
  return (now - before) / before * 100;
}

// ---------- Неделя ----------

DateTime mondayOf(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return addDays(day, -(day.weekday - 1));
}

class WeekStats {
  final DateTime monday;
  double total = 0;
  double prevTotal = 0;
  int receipts = 0;
  String? topGroup;
  double topGroupSum = 0;
  WeekStats(this.monday);
}

WeekStats computeWeek(List<Receipt> all, DateTime monday) {
  final w = WeekStats(monday);
  final next = addDays(monday, 7);
  final prev = addDays(monday, -7);
  final groups = <String, double>{};
  for (final r in all) {
    final d = DateTime(r.date.year, r.date.month, r.date.day);
    if (!d.isBefore(monday) && d.isBefore(next)) {
      w.receipts++;
      for (final it in r.items) {
        final eur = it.sum * r.rate;
        w.total += eur;
        final g = catById(it.cat).groupId;
        groups[g] = (groups[g] ?? 0) + eur;
      }
    } else if (!d.isBefore(prev) && d.isBefore(monday)) {
      w.prevTotal += r.totalBase;
    }
  }
  groups.forEach((k, v) {
    if (v > w.topGroupSum) {
      w.topGroupSum = v;
      w.topGroup = k;
    }
  });
  return w;
}

// ---------- Итоги года ----------

class YearReview {
  final int year;
  double total = 0;
  int receipts = 0;
  int items = 0;
  int activeMonths = 0;
  int noSpendDays = 0;
  int daysInPeriod = 0;
  final Map<String, double> byGroup = {};
  String? topStore;
  int topStoreVisits = 0;
  double topStoreSum = 0;
  Item? priciest;
  String? priciestStore;
  double priciestEur = 0;
  String? favItem;
  int favItemCount = 0;
  double favItemSum = 0;
  DateTime? bestMonth;
  double bestMonthSum = 0;
  double alcohol = 0;
  double beer = 0;
  double eatout = 0;
  YearReview(this.year);
}

YearReview computeYearReview(List<Receipt> all, int year) {
  final y = YearReview(year);
  final storeVisits = <String, int>{};
  final storeSum = <String, double>{};
  final storeName = <String, String>{};
  final itemCount = <String, int>{};
  final itemSum = <String, double>{};
  final itemName = <String, String>{};
  final monthSum = List<double>.filled(12, 0);
  final days = <String>{};
  for (final r in all) {
    if (r.date.year != year) continue;
    y.receipts++;
    days.add(dateKey(r.date));
    if (r.source != 'recurring') {
      final sk = storeKey(r.store);
      storeVisits[sk] = (storeVisits[sk] ?? 0) + 1;
      storeSum[sk] = (storeSum[sk] ?? 0) + r.totalBase;
      storeName[sk] = storeTitle(r.store);
    }
    for (final it in r.items) {
      final eur = it.sum * r.rate;
      y.total += eur;
      y.items++;
      monthSum[r.date.month - 1] += eur;
      final cat = catById(it.cat);
      y.byGroup[cat.groupId] = (y.byGroup[cat.groupId] ?? 0) + eur;
      if (cat.groupId == 'alcohol') y.alcohol += eur;
      if (cat.id == 'alc_beer') y.beer += eur;
      if (cat.groupId == 'eatout') y.eatout += eur;
      if (cat.id != 'oth_pfand' && r.source != 'recurring') {
        final unit = it.qty > 0 ? eur / it.qty : eur;
        if (unit > y.priciestEur) {
          y.priciestEur = unit;
          y.priciest = it;
          y.priciestStore = r.store;
        }
        final k = it.key;
        if (k.isNotEmpty) {
          itemCount[k] = (itemCount[k] ?? 0) + 1;
          itemSum[k] = (itemSum[k] ?? 0) + eur;
          itemName[k] = it.name;
        }
      }
    }
  }
  storeVisits.forEach((k, v) {
    if (k.isEmpty) return; // «любимый магазин» без названия — не магазин
    if (v > y.topStoreVisits || (v == y.topStoreVisits && (storeSum[k] ?? 0) > y.topStoreSum)) {
      y.topStoreVisits = v;
      y.topStoreSum = storeSum[k] ?? 0;
      y.topStore = storeName[k];
    }
  });
  itemCount.forEach((k, v) {
    if (v > y.favItemCount) {
      y.favItemCount = v;
      y.favItem = itemName[k];
      y.favItemSum = itemSum[k] ?? 0;
    }
  });
  for (var i = 0; i < 12; i++) {
    if (monthSum[i] > 0) y.activeMonths++;
    if (monthSum[i] > y.bestMonthSum) {
      y.bestMonthSum = monthSum[i];
      y.bestMonth = DateTime(year, i + 1);
    }
  }
  // Дни без трат — с первого чека года до конца года (или до сегодня).
  final now = DateTime.now();
  DateTime? first;
  for (final r in all) {
    if (r.date.year == year && (first == null || r.date.isBefore(first))) first = r.date;
  }
  if (first != null) {
    var end = DateTime(year, 12, 31);
    final today = DateTime(now.year, now.month, now.day);
    if (end.isAfter(today)) end = today;
    for (var d = DateTime(first.year, first.month, first.day);
        !d.isAfter(end);
        d = DateTime(d.year, d.month, d.day + 1)) {
      y.daysInPeriod++;
      if (!days.contains(dateKey(d))) y.noSpendDays++;
    }
  }
  return y;
}

bool yearHasData(List<Receipt> all, int year) => all.any((r) => r.date.year == year);

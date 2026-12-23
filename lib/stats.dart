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

  /// Повседневные траты по подкатегориям — без крупных разовых покупок.
  /// По ним считается «что изменилось к прошлому месяцу».
  Map<String, double> everydayByCat = {};

  /// Крупные разовые покупки месяца, от самой дорогой.
  List<OneOff> oneOffs = [];
}

/// Крупная разовая покупка: позиция чека и сам чек.
class OneOff {
  final Receipt receipt;
  final Item item;
  final double sum; // в основной валюте
  OneOff(this.receipt, this.item, this.sum);
}

/// Группы повседневных трат: в них даже дорогая позиция — не «разовая».
const Set<String> kEverydayGroups = {'food', 'drinks', 'sweets', 'alcohol', 'eatout'};

/// Счета и подписки — платятся регулярно, даже если не внесены как регулярные.
const Set<String> kBillCats = {'tech_phone', 'tech_internet', 'tech_soft', 'fun_streaming'};

/// Крупная разовая трата: позиция дороже ~40 € вне повседневных групп
/// (стоматолог, мебель, техника, билеты). Не разовые: регулярные траты,
/// счета и подписки, а также платежи, которые повторяются из месяца в месяц
/// ([repeating] — id таких чеков, см. [repeatingReceipts]).
bool isOneOff(Receipt r, Item it, Set<String> repeating) {
  if (r.source == 'recurring' || it.cat == 'oth_pfand' || kBillCats.contains(it.cat)) return false;
  final g = catById(it.cat).groupId;
  if (kEverydayGroups.contains(g) || g == 'housing') return false;
  if (repeating.contains(r.id)) return false;
  return it.sum * r.rate >= eurApprox(40);
}

/// Чеки месяца [month], у которых в соседние полгода есть «двойник» в другом
/// месяце: тот же магазин и почти та же сумма (±15 %) — это платёж по
/// расписанию (связь, подписка), а не разовая покупка.
Set<String> repeatingReceipts(List<Receipt> all, DateTime month) {
  final from = DateTime(month.year, month.month - 6);
  final to = DateTime(month.year, month.month + 7);
  final byStore = <String, List<Receipt>>{};
  for (final r in all) {
    if (r.date.isBefore(from) || !r.date.isBefore(to)) continue;
    final k = storeKey(r.store);
    if (k.isEmpty) continue;
    byStore.putIfAbsent(k, () => []).add(r);
  }
  final out = <String>{};
  for (final list in byStore.values) {
    for (final r in list) {
      if (!sameMonth(r.date, month)) continue;
      final t = r.totalBase;
      if (t <= 0) continue;
      if (list.any((o) => !sameMonth(o.date, r.date) && (o.totalBase - t).abs() <= t * 0.15)) out.add(r.id);
    }
  }
  return out;
}

/// Настоящий товар из распознанного чека — только такие позиции можно
/// сравнивать по цене. Траты, внесённые вручную или из выписки, называются
/// по магазину или категории («Мебель и декор», «Sandpassage») — это не товары.
bool isRealProduct(Receipt r, Item it) {
  if (r.source != 'scan' || it.sum <= 0 || it.qty <= 0 || it.cat == 'oth_pfand') return false;
  final k = it.key;
  if (k.length < 3) return false;
  if (k == storeKey(r.store) || k == normName(r.store)) return false;
  if (k == normName(catById(it.cat).name) || k == normName(catById(it.cat).ru)) return false;
  return true;
}

/// Цена за единицу для сравнения: за кг/л, если вес или объём известен,
/// иначе за штуку. (единица, цена за неё в основной валюте, сколько единиц)
(String, double, double) unitPrice(Receipt r, Item it) {
  final per = it.perMeasure;
  final m = it.measure;
  if (per != null && m != null) return (m.unit, per * r.rate, m.amount);
  return ('pc', it.sum * r.rate / it.qty, it.qty);
}

/// «кг», «л» или «шт.» для [unitPrice].
String unitLabel(String unit) => unit == 'pc' ? tr('шт.') : measureUnitLabel(unit);

MonthStats computeMonth(List<Receipt> all, DateTime month) {
  final s = MonthStats();
  s.daily = List<double>.filled(daysIn(month), 0);

  final storeSum = <String, double>{};
  final storeCnt = <String, int>{};
  final storeName = <String, String>{};
  final itemSum = <String, double>{};
  final itemCnt = <String, int>{};
  final itemName = <String, String>{};
  final repeating = repeatingReceipts(all, month);

  for (final r in all) {
    if (!sameMonth(r.date, month)) continue;
    s.receiptCount++;
    // в «магазины» — только настоящие чеки: «Вручную» и строки выписок — не магазины
    final isShop = r.source == 'scan';
    final sk = storeKey(r.store);
    if (isShop) {
      storeName.putIfAbsent(sk, () => storeTitle(r.store));
      storeCnt[sk] = (storeCnt[sk] ?? 0) + 1;
    }
    for (final it in r.items) {
      final eur = it.sum * r.rate; // статистика всегда в основной валюте
      s.total += eur;
      s.daily[r.date.day - 1] += eur;
      s.byCat[it.cat] = (s.byCat[it.cat] ?? 0) + eur;
      final g = catById(it.cat).groupId;
      s.byGroup[g] = (s.byGroup[g] ?? 0) + eur;
      if (isOneOff(r, it, repeating)) {
        s.oneOffs.add(OneOff(r, it, eur));
      } else {
        s.everydayByCat[it.cat] = (s.everydayByCat[it.cat] ?? 0) + eur;
      }
      if (isShop) storeSum[sk] = (storeSum[sk] ?? 0) + eur;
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
  s.oneOffs.sort((a, b) => b.sum.compareTo(a.sum));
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
  final double unit; // цена за единицу (кг, л или штуку) в основной валюте
  final double qty; // сколько единиц куплено
  final DateTime date;
  _P(this.unit, this.qty, this.date);
}

/// Сумма в год без копеек: «≈ 237 €» читается проще, чем «237,00 €».
String _whole(double v) => '${v.round()}';

List<Insight> buildInsights(List<Receipt> all, DateTime month) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final mEnd = DateTime(month.year, month.month, daysIn(month));
  // конец периода — конец выбранного месяца, но не позже сегодняшнего дня
  final end = mEnd.isAfter(today) ? today : mEnd;
  final first = firstSpendDay(all);
  bool inWindow(DateTime d, DateTime from) => !d.isBefore(from) && !d.isAfter(end);

  final habits = <Insight>[];
  final cheaper = <(double, Insight)>[];
  final rises = <(double, Insight)>[];

  // 1. Привычки в цифрах за год: еда вне дома, сладкое, алкоголь — сколько
  //    раз, сколько за раз и во что это складывается за год при таком темпе.
  var from90 = addDays(end, -89);
  if (first != null && first.isAfter(from90)) from90 = first;
  final span90 = end.difference(from90).inDays + 1;
  if (span90 >= 14) {
    const habitGroups = ['eatout', 'sweets', 'alcohol'];
    for (final gid in habitGroups) {
      final visits = <String>{}; // покупка = чек, а не каждая позиция в нём
      var sum = 0.0;
      final subSum = <String, double>{};
      for (final r in all) {
        if (!inWindow(r.date, from90) || r.source == 'recurring') continue;
        var hit = false;
        for (final it in r.items) {
          if (it.sum <= 0 || it.cat == 'oth_pfand') continue;
          final cat = catById(it.cat);
          if (cat.groupId != gid) continue;
          final v = it.sum * r.rate;
          sum += v;
          subSum[cat.id] = (subSum[cat.id] ?? 0) + v;
          hit = true;
        }
        if (hit) visits.add(r.id);
      }
      final perMonth = visits.length / span90 * 30.4;
      if (perMonth < 3 || sum < eurApprox(10)) continue;
      final perYear = sum / span90 * 365;
      final top = subSum.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      final topText = top.take(2).map((e) => catById(e.key).name.toLowerCase()).join(', ');
      habits.add(Insight(
        groupById(gid).name,
        tr('Покупок в месяц: около {0}, в среднем {1} € за раз (больше всего: {2}). При таком темпе это около {3} € в год.',
            [perMonth.round(), money(sum / visits.length), topText, _whole(perYear)]),
        tr('≈ {0} € в год', [_whole(perYear)]),
        false,
        groupId: gid,
      ));
    }
  }

  // Цены настоящих товаров из чеков за полгода: товар → единица → магазин → покупки.
  var from180 = addDays(end, -179);
  if (first != null && first.isAfter(from180)) from180 = first;
  final span180 = end.difference(from180).inDays + 1;
  final data = <String, Map<String, List<_P>>>{};
  final names = <String, String>{};
  final storeNames = <String, String>{};
  for (final r in all) {
    if (!inWindow(r.date, from180)) continue;
    final sk = storeKey(r.store);
    if (sk.isEmpty) continue;
    storeNames.putIfAbsent(sk, () => r.store.trim());
    for (final it in r.items) {
      if (!isRealProduct(r, it)) continue;
      final (unit, price, qty) = unitPrice(r, it);
      if (price <= 0 || qty <= 0) continue;
      final k = '${it.key}|$unit';
      names[k] = it.name;
      data.putIfAbsent(k, () => {}).putIfAbsent(sk, () => []).add(_P(price, qty, r.date));
    }
  }
  String productKey(String k) => k.substring(0, k.lastIndexOf('|'));
  String unitOf(String k) => k.substring(k.lastIndexOf('|') + 1);

  // 2. Тот же товар дешевле в другом магазине — и сколько это в год при том,
  //    как часто вы его там берёте.
  if (span180 >= 14) {
    for (final e in data.entries) {
      if (e.value.length < 2) continue;
      final avg = <String, double>{};
      final qty = <String, double>{};
      final cnt = <String, int>{};
      e.value.forEach((sk, ps) {
        var q = 0.0, s = 0.0;
        for (final p in ps) {
          q += p.qty;
          s += p.unit * p.qty;
        }
        avg[sk] = s / q;
        qty[sk] = q;
        cnt[sk] = ps.length;
      });
      final best = avg.entries.reduce((a, b) => a.value <= b.value ? a : b).key;
      String? worst;
      var worstYear = 0.0;
      avg.forEach((sk, v) {
        if (sk == best || v < avg[best]! * 1.05) return;
        // столько вы переплачиваете в год, беря товар здесь, а не в дешёвом магазине
        final y = (v - avg[best]!) * qty[sk]! / span180 * 365;
        if (y > worstYear) {
          worstYear = y;
          worst = sk;
        }
      });
      final w = worst;
      if (w == null || worstYear < eurApprox(3)) continue;
      final perMonth = cnt[w]! / span180 * 30.4;
      final u = unitLabel(unitOf(e.key));
      cheaper.add((
        worstYear,
        Insight(
          tr('«{0}» дешевле в {1}', [names[e.key]!, storeNames[best] ?? best]),
          tr('{0}: {1} € за {2}, {3}: {4} € за {2}. Покупок в {3}: {5}. Если брать в {0}, это около {6} € в год.', [
            storeNames[best] ?? best,
            money(avg[best]!),
            u,
            storeNames[w] ?? w,
            money(avg[w]!),
            perMonth >= 1
                ? tr('около {0} в месяц', [perMonth.round()])
                : tr('{0} за {1} дн.', [cnt[w]!, span180]),
            _whole(worstYear),
          ]),
          tr('−{0} € в год', [_whole(worstYear)]),
          true,
          productKey: productKey(e.key),
          productName: names[e.key],
        ),
      ));
    }
  }

  // 3. Подорожало — только то, что вы брали в одном магазине хотя бы 3 раза:
  //    последняя цена против средней прежней, за ту же единицу.
  for (final e in data.entries) {
    e.value.forEach((sk, ps) {
      if (ps.length < 3) return;
      final list = List<_P>.from(ps)..sort((a, b) => a.date.compareTo(b.date));
      final last = list.last;
      final before = list.sublist(0, list.length - 1);
      if (!last.date.isAfter(before.last.date) || end.difference(last.date).inDays > 60) return;
      final prevAvg = before.fold<double>(0, (a, p) => a + p.unit) / before.length;
      if (prevAvg <= 0) return;
      final pct = (last.unit - prevAvg) / prevAvg * 100;
      if (pct < 10 || last.unit - prevAvg < eurApprox(0.10)) return;
      final u = unitLabel(unitOf(e.key));
      rises.add((
        pct,
        Insight(
          tr('Подорожало: {0}', [names[e.key]!]),
          tr('В {0} раньше в среднем {1} € за {2}, в последний раз {3} € за {2}. Покупок: {4}.',
              [storeNames[sk] ?? sk, money(prevAvg), u, money(last.unit), list.length]),
          '+${pct.round()} %',
          false,
          productKey: productKey(e.key),
          productName: names[e.key],
        ),
      ));
    });
  }

  cheaper.sort((a, b) => b.$1.compareTo(a.$1));
  rises.sort((a, b) => b.$1.compareTo(a.$1));
  return [
    ...habits,
    ...cheaper.take(2).map((e) => e.$2),
    ...rises.take(2).map((e) => e.$2),
  ];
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

/// Что изменилось в повседневных тратах (без крупных разовых покупок —
/// иначе один стоматолог или диван заслоняет всё остальное).
List<CatChange> catChanges(MonthStats cur, MonthStats prev) {
  final keys = {...cur.everydayByCat.keys, ...prev.everydayByCat.keys};
  final out = <CatChange>[];
  for (final k in keys) {
    final a = prev.everydayByCat[k] ?? 0;
    final b = cur.everydayByCat[k] ?? 0;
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
    if (r.source == 'scan') {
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

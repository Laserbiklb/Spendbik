import 'format.dart';
import 'models.dart';

/// Итог по товару внутри среза.
class ItemAgg {
  final String key;
  String name;
  double sum = 0;
  double qty = 0;
  int count = 0;
  ItemAgg(this.key, this.name);
  double get unit => qty > 0 ? sum / qty : sum;
}

/// Итог по магазину внутри среза.
class StoreAgg {
  final String key;
  String name;
  double sum = 0;
  int visits = 0;
  StoreAgg(this.key, this.name);
}

/// Срез трат: всё, что нужно для сводок, по набору чеков.
class Slice {
  double total = 0;
  int receiptCount = 0;
  final Map<String, double> groups = {};
  final Map<String, double> cats = {};
  final Map<String, ItemAgg> items = {};
  final Map<String, StoreAgg> stores = {};
  final Map<String, double> byDay = {}; // dateKey → сумма
  final List<Receipt> receipts = [];
  Receipt? biggest;
  double biggestSum = 0;

  double get avgReceipt => receiptCount > 0 ? total / receiptCount : 0;

  List<MapEntry<String, double>> get groupsSorted =>
      groups.entries.where((e) => e.value > 0.005).toList()..sort((a, b) => b.value.compareTo(a.value));

  List<MapEntry<String, double>> get catsSorted =>
      cats.entries.where((e) => e.value > 0.005).toList()..sort((a, b) => b.value.compareTo(a.value));

  List<ItemAgg> get itemsBySum =>
      items.values.where((i) => i.sum > 0.005).toList()..sort((a, b) => b.sum.compareTo(a.sum));

  List<ItemAgg> get itemsByCount =>
      items.values.where((i) => i.sum > 0.005).toList()
        ..sort((a, b) {
          final c = b.count.compareTo(a.count);
          return c != 0 ? c : b.sum.compareTo(a.sum);
        });

  List<StoreAgg> get storesSorted =>
      stores.values.where((s) => s.sum > 0.005).toList()..sort((a, b) => b.sum.compareTo(a.sum));
}

/// Считает срез по чекам. [itemTest] — учитывать только подходящие позиции.
Slice makeSlice(Iterable<Receipt> rs, {bool Function(Item)? itemTest}) {
  final s = Slice();
  for (final r in rs) {
    var rSum = 0.0;
    var any = false;
    for (final it in r.items) {
      if (itemTest != null && !itemTest(it)) continue;
      any = true;
      final v = it.sum * r.rate;
      rSum += v;
      final cat = catById(it.cat);
      s.cats[cat.id] = (s.cats[cat.id] ?? 0) + v;
      s.groups[cat.groupId] = (s.groups[cat.groupId] ?? 0) + v;
      if (it.cat == 'oth_pfand') continue;
      final a = s.items.putIfAbsent(it.key, () => ItemAgg(it.key, it.name));
      a.sum += v;
      a.qty += it.qty > 0 ? it.qty : 1;
      a.count++;
    }
    if (!any) continue;
    s.receipts.add(r);
    s.receiptCount++;
    s.total += rSum;
    final dk = dateKey(r.date);
    s.byDay[dk] = (s.byDay[dk] ?? 0) + rSum;
    // магазины — только по настоящим чекам («Вручную» и выписки — не магазины)
    if (r.source == 'scan') {
      final sk = storeKey(r.store);
      final st = s.stores.putIfAbsent(sk, () => StoreAgg(sk, storeTitle(r.store)));
      st.sum += rSum;
      st.visits++;
    }
    if (rSum > s.biggestSum) {
      s.biggestSum = rSum;
      s.biggest = r;
    }
  }
  s.receipts.sort((a, b) {
    final d = b.date.compareTo(a.date);
    return d != 0 ? d : b.id.compareTo(a.id);
  });
  return s;
}

/// Чеки в интервале дат [from; to] включительно.
Iterable<Receipt> inRange(Iterable<Receipt> all, DateTime from, DateTime to) {
  final a = DateTime(from.year, from.month, from.day);
  final b = DateTime(to.year, to.month, to.day);
  return all.where((r) => !r.date.isBefore(a) && !r.date.isAfter(b));
}

/// Изменение суммы: строка вида «+12 %» / «−5 %»; null, если сравнивать не с чем.
double? pctChange(double cur, double prev) {
  if (prev <= 0.5) return null;
  return (cur - prev) / prev * 100;
}

/// Изменения по группам между двумя срезами, отсортированы по модулю разницы.
List<(String, double, double)> groupChanges(Slice cur, Slice prev) {
  final keys = {...cur.groups.keys, ...prev.groups.keys};
  final out = <(String, double, double)>[
    for (final k in keys) (k, cur.groups[k] ?? 0, prev.groups[k] ?? 0),
  ];
  out.removeWhere((e) => (e.$2 - e.$3).abs() < 0.5);
  out.sort((a, b) => (b.$2 - b.$3).abs().compareTo((a.$2 - a.$3).abs()));
  return out;
}

/// Товары, которых ни разу не было в чеках до [before].
List<ItemAgg> newItems(Slice s, Iterable<Receipt> all, DateTime before) {
  final seen = <String>{};
  for (final r in all) {
    if (!r.date.isBefore(before)) continue;
    for (final it in r.items) {
      seen.add(it.key);
    }
  }
  return s.itemsBySum.where((i) => !seen.contains(i.key)).toList();
}

/// Понедельник недели, в которую попадает [d].
DateTime weekStart(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return addDays(day, -(day.weekday - 1));
}

/// Первый день, с которого в приложении есть траты (без регулярных — их
/// могут задним числом начать с давней даты). null — трат нет.
DateTime? firstSpendDay(List<Receipt> all) {
  DateTime? f;
  for (final r in all) {
    if (r.source == 'recurring') continue;
    if (f == null || r.date.isBefore(f)) f = r.date;
  }
  return f == null ? null : DateTime(f.year, f.month, f.day);
}

/// Сколько полных месяцев из [n] месяцев перед [month] приложение уже вело
/// учёт — на это число и делить «среднее за n месяцев».
int monthsWithData(List<Receipt> all, DateTime month, int n) {
  final f = firstSpendDay(all);
  if (f == null) return 0;
  var k = 0;
  for (var i = 1; i <= n; i++) {
    final m = DateTime(month.year, month.month - i);
    // месяц считается, если учёт начался не позже его 7-го числа
    if (!DateTime(f.year, f.month, f.day).isAfter(DateTime(m.year, m.month, 7))) k++;
  }
  return k;
}

/// Траты прошлого месяца только до того же числа, что сегодня, — чтобы
/// сравнивать неполный текущий месяц с такой же частью прошлого.
bool inPrevMonthUpToToday(Receipt r, DateTime prevMonth, DateTime today) =>
    r.date.year == prevMonth.year && r.date.month == prevMonth.month && r.date.day <= today.day;

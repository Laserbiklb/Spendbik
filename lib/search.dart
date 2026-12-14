import 'format.dart';
import 'models.dart';
import 'i18n.dart';

/// Одна покупка: позиция чека вместе с чеком, суммы в евро.
class Purchase {
  final Receipt receipt;
  final Item item;
  Purchase(this.receipt, this.item);

  double get sumEur => item.sum * receipt.rate;
  double get unitEur => item.qty > 0 ? sumEur / item.qty : sumEur;

  /// Цена за кг или литр в основной валюте; null — вес/объём неизвестен.
  double? get perMeasureBase {
    final p = item.perMeasure;
    return p == null ? null : p * receipt.rate;
  }
}

/// Все покупки, подходящие под фильтр, от новых к старым.
List<Purchase> findPurchases(List<Receipt> all, bool Function(Item) test) {
  final out = <Purchase>[];
  for (final r in all) {
    for (final it in r.items) {
      if (test(it)) out.add(Purchase(r, it));
    }
  }
  out.sort((a, b) {
    final c = b.receipt.date.compareTo(a.receipt.date);
    return c != 0 ? c : b.receipt.id.compareTo(a.receipt.id);
  });
  return out;
}

/// Найденный товар (все покупки с одинаковым нормализованным названием).
class ItemHit {
  final String key;
  String name;
  int count = 0;
  double sumEur = 0;
  DateTime last;
  ItemHit(this.key, this.name, this.last);
}

List<ItemHit> searchItems(List<Receipt> all, String query) {
  final q = normName(query);
  if (q.isEmpty) return [];
  final map = <String, ItemHit>{};
  for (final r in all) {
    for (final it in r.items) {
      final k = it.key;
      if (k.isEmpty || !k.contains(q)) continue;
      final h = map.putIfAbsent(k, () => ItemHit(k, it.name, r.date));
      h.count++;
      h.sumEur += it.sum * r.rate;
      if (!r.date.isBefore(h.last)) {
        h.last = r.date;
        h.name = it.name;
      }
    }
  }
  final list = map.values.toList()..sort((a, b) => b.sumEur.compareTo(a.sumEur));
  return list;
}

/// Подкатегории, в названии которых (или в названии их группы) есть запрос.
List<Cat> searchCats(String query) {
  final q = normName(query);
  if (q.length < 2) return [];
  return kCats
      .where((c) => normName(c.name).contains(q) || normName(c.group.name).contains(q))
      .toList();
}

/// Итог по магазину для экрана товара/категории.
class StoreStat {
  final String name;
  double sumEur = 0;
  double qty = 0;
  int count = 0;

  /// Для цены за кг/л: сумма и вес/объём покупок, где он известен.
  double mSum = 0;
  double mAmount = 0;
  String? mUnit;
  StoreStat(this.name);
  double get avgUnit => qty > 0 ? sumEur / qty : 0;

  /// Средняя цена за кг или литр; null — неизвестна.
  double? get perMeasure => mAmount > 0 ? mSum / mAmount : null;
}

List<StoreStat> storeStats(List<Purchase> ps) {
  final map = <String, StoreStat>{};
  for (final p in ps) {
    final k = normName(p.receipt.store);
    final name = p.receipt.store.trim().isEmpty ? tr('Без названия') : p.receipt.store.trim();
    final s = map.putIfAbsent(k, () => StoreStat(name));
    s.sumEur += p.sumEur;
    s.qty += p.item.qty > 0 ? p.item.qty : 1;
    s.count++;
    final m = p.item.measure;
    if (m != null && p.item.perMeasure != null && (s.mUnit == null || s.mUnit == m.unit)) {
      s.mUnit = m.unit;
      s.mSum += p.sumEur;
      s.mAmount += m.amount;
    }
  }
  return map.values.toList();
}

/// Строка сравнения «цена за кг/л» для экрана категории.
class MeasureRow {
  final String key;
  final String name;
  final String unit;
  final String bestStore;
  final double bestPrice;
  final int count;
  MeasureRow(this.key, this.name, this.unit, this.bestStore, this.bestPrice, this.count);
}

/// Товары категории с известным весом/объёмом: лучшая цена за кг/л и где.
List<MeasureRow> measureRows(List<Purchase> ps) {
  final byKey = <String, List<Purchase>>{};
  for (final p in ps) {
    if (p.perMeasureBase == null) continue;
    byKey.putIfAbsent(p.item.key, () => []).add(p);
  }
  final out = <MeasureRow>[];
  byKey.forEach((k, list) {
    final unit = list.first.item.measure!.unit;
    final stores = storeStats([for (final p in list) if (p.item.measure!.unit == unit) p]);
    StoreStat? best;
    for (final s in stores) {
      final v = s.perMeasure;
      if (v == null) continue;
      if (best == null || v < best.perMeasure!) best = s;
    }
    if (best == null) return;
    out.add(MeasureRow(k, list.first.item.name, unit, best.name, best.perMeasure!, list.length));
  });
  out.sort((a, b) {
    final u = a.unit.compareTo(b.unit);
    return u != 0 ? u : a.bestPrice.compareTo(b.bestPrice);
  });
  return out;
}

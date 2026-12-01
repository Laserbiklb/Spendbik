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
  StoreStat(this.name);
  double get avgUnit => qty > 0 ? sumEur / qty : 0;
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
  }
  return map.values.toList();
}

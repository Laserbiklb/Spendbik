import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../search.dart';
import '../store.dart';
import '../theme.dart';
import 'items_page.dart';
import 'receipt_tile.dart';
import 'motion.dart';
import 'widgets.dart';
import '../i18n.dart';

/// Все чеки по месяцам и поиск по магазинам, товарам и категориям.
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  final TextEditingController _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final c = AppColors.of(context);
        final query = _q.text.trim();
        return Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 12, 4),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: tr('Назад'),
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.arrow_back),
                      ),
                      Text(
                        tr('Все чеки'),
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: TextField(
                    controller: _q,
                    onChanged: (_) => setState(() {}),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: tr('Магазин, товар или категория: «пиво», «Lidl»…'),
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: query.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(_q.clear),
                            ),
                      filled: true,
                      fillColor: c.card,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    children: query.isEmpty ? staggered(_all(c)) : _search(c, query),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Все чеки, сгруппированные по месяцам.
  List<Widget> _all(AppColors c) {
    final list = store.sortedReceipts();
    if (list.isEmpty) {
      return [
        Panel(child: Text(tr('Чеков пока нет.'), style: TextStyle(color: c.muted))),
      ];
    }
    final groups = <DateTime, List<Receipt>>{};
    for (final r in list) {
      groups.putIfAbsent(DateTime(r.date.year, r.date.month), () => []).add(r);
    }
    final out = <Widget>[];
    for (final e in groups.entries) {
      var sum = 0.0;
      for (final r in e.value) {
        sum += r.totalBase;
      }
      out.add(Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
        child: Row(
          children: [
            Expanded(child: SectionTitle(monthTitle(e.key))),
            Text('${money(sum)} $baseSym',
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w600, color: c.muted)),
          ],
        ),
      ));
      out.add(Panel(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Column(
          children: [
            for (var i = 0; i < e.value.length; i++)
              ReceiptTile(receipt: e.value[i], last: i == e.value.length - 1),
          ],
        ),
      ));
      out.add(const SizedBox(height: 12));
    }
    return out;
  }

  List<Widget> _search(AppColors c, String query) {
    final q = normName(query);
    final out = <Widget>[];

    // Категории
    final cats = <MapEntry<Cat, double>>[];
    for (final cat in searchCats(query)) {
      var sum = 0.0;
      for (final r in store.receipts) {
        for (final it in r.items) {
          if (it.cat == cat.id) sum += it.sum * r.rate;
        }
      }
      if (sum != 0) cats.add(MapEntry(cat, sum));
    }
    cats.sort((a, b) => b.value.compareTo(a.value));

    // Товары
    final items = searchItems(store.receipts, query);

    // Чеки: по магазину или по товарам внутри
    final receipts = <MapEntry<Receipt, String?>>[];
    for (final r in store.sortedReceipts()) {
      final byStore = normName(r.store).contains(q);
      final matched = <String>[];
      for (final it in r.items) {
        if (it.key.contains(q)) matched.add(it.name);
      }
      if (byStore || matched.isNotEmpty) {
        receipts.add(MapEntry(r, matched.isEmpty ? null : matched.join(', ')));
      }
    }

    if (cats.isEmpty && items.isEmpty && receipts.isEmpty) {
      return [
        Panel(
          child: Text(tr('Ничего не найдено по запросу «{0}».', [query]),
              style: TextStyle(color: c.muted)),
        ),
      ];
    }

    if (cats.isNotEmpty) {
      out.add(_title(tr('Категории')));
      out.add(Panel(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Column(
          children: [
            for (var i = 0; i < cats.length; i++)
              _row(
                c,
                last: i == cats.length - 1,
                dot: cats[i].key.color,
                title: cats[i].key.name,
                sub: cats[i].key.group.name,
                value: '${money(cats[i].value)} $baseSym',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ItemsPage.category(cats[i].key))),
              ),
          ],
        ),
      ));
    }

    if (items.isNotEmpty) {
      final shown = items.take(30).toList();
      out.add(_title(tr('Товары')));
      out.add(Panel(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Column(
          children: [
            for (var i = 0; i < shown.length; i++)
              _row(
                c,
                last: i == shown.length - 1,
                title: shown[i].name,
                sub: tr('покупок: {0} · последняя {1}', [shown[i].count, dateStr(shown[i].last)]),
                value: '${money(shown[i].sumEur)} $baseSym',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        ItemsPage.product(shown[i].key, shown[i].name))),
              ),
          ],
        ),
      ));
    }

    if (receipts.isNotEmpty) {
      final shown = receipts.take(50).toList();
      out.add(_title(tr('Чеки ({0})', [receipts.length])));
      out.add(Panel(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Column(
          children: [
            for (var i = 0; i < shown.length; i++)
              ReceiptTile(
                receipt: shown[i].key,
                note: shown[i].value,
                last: i == shown.length - 1,
              ),
          ],
        ),
      ));
    }
    return out;
  }

  Widget _title(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
        child: SectionTitle(t),
      );

  Widget _row(
    AppColors c, {
    required bool last,
    required String title,
    required String sub,
    required String value,
    required VoidCallback onTap,
    Color? dot,
  }) {
    return Tap(
      radius: 16,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: c.line)),
        ),
        child: Row(
          children: [
            if (dot != null) ...[Dot(dot), const SizedBox(width: 10)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(sub, style: TextStyle(fontSize: 12, color: c.muted)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(value,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            Icon(Icons.chevron_right, size: 18, color: c.muted),
          ],
        ),
      ),
    );
  }
}

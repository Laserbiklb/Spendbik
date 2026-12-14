import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../search.dart';
import '../store.dart';
import '../theme.dart';
import 'charts.dart';
import 'receipt_editor.dart';
import 'receipts_page.dart';
import '../stats.dart' show sameMonth;
import 'motion.dart';
import 'widgets.dart';
import '../i18n.dart';

/// Карточка товара или подкатегории: сколько потрачено за всё время,
/// по месяцам, по магазинам (с ценой за единицу) и список покупок.
class ItemsPage extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool Function(Item) test;

  /// true — это один товар: показываем цену за единицу и где дешевле.
  final bool product;

  const ItemsPage({
    super.key,
    required this.title,
    required this.test,
    this.subtitle,
    this.product = false,
  });

  /// Карточка одного товара по нормализованному названию.
  factory ItemsPage.product(String key, String name) => ItemsPage(
        title: name,
        subtitle: tr('Товар'),
        product: true,
        test: (it) => it.key == key,
      );

  /// Все покупки группы (например, «Еда вне дома»).
  factory ItemsPage.group(Group g) => ItemsPage(
        title: g.name,
        subtitle: tr('Группа'),
        test: (it) => catById(it.cat).groupId == g.id,
      );

  /// Все покупки подкатегории.
  factory ItemsPage.category(Cat cat) => ItemsPage(
        title: cat.name,
        subtitle: cat.group.name,
        test: (it) => it.cat == cat.id,
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final c = AppColors.of(context);
        final ps = findPurchases(store.receipts, test);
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
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.w700),
                            ),
                            if (subtitle != null)
                              Text(subtitle!,
                                  style: TextStyle(fontSize: 13, color: c.muted)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ps.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(20),
                          child: Panel(
                            child: Text(tr('Покупок пока нет.'),
                                style: TextStyle(color: c.muted)),
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                          children: staggered(_content(context, c, ps)),
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<Widget> _content(BuildContext context, AppColors c, List<Purchase> ps) {
    var total = 0.0;
    for (final p in ps) {
      total += p.sumEur;
    }
    final first = ps.last.receipt.date;
    final now = DateTime.now();
    final monthsSpan =
        (now.year - first.year) * 12 + now.month - first.month + 1;
    final perMonth = total / (monthsSpan < 1 ? 1 : monthsSpan);

    // Последние 12 месяцев
    final months = [
      for (var i = 11; i >= 0; i--) DateTime(now.year, now.month - i),
    ];
    final byMonth = List<double>.filled(12, 0);
    for (final p in ps) {
      final d = p.receipt.date;
      final idx = 11 - ((now.year - d.year) * 12 + now.month - d.month);
      if (idx >= 0 && idx < 12) byMonth[idx] += p.sumEur;
    }

    final stores = storeStats(ps);
    if (product) {
      stores.sort((a, b) => a.avgUnit.compareTo(b.avgUnit));
    } else {
      stores.sort((a, b) => b.sumEur.compareTo(a.sumEur));
    }
    var maxStore = 0.0;
    for (final s in stores) {
      if (s.sumEur > maxStore) maxStore = s.sumEur;
    }

    final out = <Widget>[];
    out.add(Panel(
      radius: 24,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Потрачено за всё время'), style: TextStyle(fontSize: 13, color: c.muted)),
          const SizedBox(height: 4),
          AnimatedNumber(
              value: total,
              format: (v) => '${money(v)} $baseSym',
              style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(
            tr('Покупок: {0} · с {1} · в среднем {2} € в месяц', [ps.length, dateStr(first), money(perMonth)]),
            style: TextStyle(fontSize: 13, height: 1.4, color: c.muted),
          ),
        ],
      ),
    ));

    out.add(const SizedBox(height: 20));
    out.add(SectionTitle(tr('По месяцам')));
    out.add(const SizedBox(height: 12));
    out.add(Panel(
      child: LabeledBars(
        labels: [for (final m in months) monthShort(m)],
        bars: [
          for (final v in byMonth) [BarPart(c.accent, v)],
        ],
        highlight: 11,
        height: 90,
        onTap: (i) {
          if (byMonth[i] <= 0) return;
          final m = months[i];
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => ReceiptsPage(
              title: title,
              subtitle: monthTitle(m),
              itemTest: test,
              test: (r) => sameMonth(r.date, m) && r.items.any(test),
            ),
          ));
        },
      ),
    ));

    out.add(const SizedBox(height: 20));
    out.add(SectionTitle(product ? tr('Где дешевле') : tr('По магазинам')));
    out.add(const SizedBox(height: 12));
    out.add(Panel(
      child: Column(
        children: [
          for (var i = 0; i < stores.length; i++)
            Tap(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => ReceiptsPage.store(stores[i].name, itemTest: test))),
              child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          stores[i].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (product && stores.length > 1 && i == 0)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Text(tr('дешевле всего'),
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: c.good)),
                        ),
                      Text(
                        product
                            ? tr('≈ {0} € за шт.', [money(stores[i].avgUnit)])
                            : '${money(stores[i].sumEur)} $baseSym',
                        style: TextStyle(fontSize: 14, color: c.muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    product
                        ? tr('покупок: {0}, всего {1} €', [stores[i].count, money(stores[i].sumEur)])
                        : tr('покупок: {0}', [stores[i].count]),
                    style: TextStyle(fontSize: 12, color: c.muted),
                  ),
                  const SizedBox(height: 6),
                  ShareBar(
                    fraction: maxStore > 0 ? stores[i].sumEur / maxStore : 0,
                    color: c.accent,
                    height: 6,
                  ),
                ],
              ),
            ),
            ),
        ],
      ),
    ));

    out.add(const SizedBox(height: 20));
    out.add(SectionTitle(tr('Покупки')));
    out.add(const SizedBox(height: 12));
    final shown = ps.take(100).toList();
    out.add(Panel(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Column(
        children: [
          for (var i = 0; i < shown.length; i++)
            Tap(
              radius: 16,
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) =>
                    ReceiptEditorPage(receipt: shown[i].receipt.copy(), isNew: false),
              )),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                decoration: BoxDecoration(
                  border: i == shown.length - 1
                      ? null
                      : Border(bottom: BorderSide(color: c.line)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            product ? shown[i].receipt.store : shown[i].item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${dateStr(shown[i].receipt.date)}'
                            '${product ? '' : ' · ${shown[i].receipt.store}'}'
                            '${shown[i].item.qty != 1 ? ' · ×${qtyStr(shown[i].item.qty)}' : ''}',
                            style: TextStyle(fontSize: 12, color: c.muted),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${money(shown[i].item.sum)} ${curSymbol(shown[i].receipt.cur)}',
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                        if (!shown[i].receipt.isBase)
                          Text('≈ ${money(shown[i].sumEur)} $baseSym',
                              style: TextStyle(fontSize: 11, color: c.muted)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ));
    if (ps.length > shown.length) {
      out.add(Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(tr('Показаны последние {0} из {1}', [shown.length, ps.length]),
            style: TextStyle(fontSize: 12, color: c.muted)),
      ));
    }
    return out;
  }
}

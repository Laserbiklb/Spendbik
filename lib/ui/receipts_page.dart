import 'package:flutter/material.dart';

import '../format.dart';
import '../i18n.dart';
import '../models.dart';
import '../stats.dart';
import '../store.dart';
import '../theme.dart';
import 'receipt_tile.dart';
import 'widgets.dart';

/// Список чеков по условию: день, неделя, месяц, магазин… Сверху — итог.
class ReceiptsPage extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool Function(Receipt) test;

  /// Какую часть чека считать в итог (например, только позиции одной категории).
  /// null — весь чек.
  final bool Function(Item)? itemTest;

  const ReceiptsPage({
    super.key,
    required this.title,
    required this.test,
    this.subtitle,
    this.itemTest,
  });

  /// Чеки за один день.
  factory ReceiptsPage.day(DateTime d) => ReceiptsPage(
        title: dateStr(d),
        subtitle: '${tr(kWeekdaysShort[d.weekday - 1])} · ${tr('Чеки за день')}',
        test: (r) => r.date.year == d.year && r.date.month == d.month && r.date.day == d.day,
      );

  /// Чеки за месяц.
  factory ReceiptsPage.month(DateTime m) => ReceiptsPage(
        title: monthTitle(m),
        subtitle: tr('Чеки за месяц'),
        test: (r) => sameMonth(r.date, m),
      );

  /// Чеки за неделю, начиная с понедельника [monday].
  factory ReceiptsPage.week(DateTime monday) {
    final end = monday.add(const Duration(days: 7));
    return ReceiptsPage(
      title: '${dateShort(monday)} – ${dateShort(end.subtract(const Duration(days: 1)))}',
      subtitle: tr('Чеки за неделю'),
      test: (r) => !r.date.isBefore(monday) && r.date.isBefore(end),
    );
  }

  /// Чеки одного магазина (за месяц [month] или за всё время).
  factory ReceiptsPage.store(String name, {DateTime? month, bool Function(Item)? itemTest}) {
    final key = normName(name);
    return ReceiptsPage(
      title: name,
      subtitle: month == null ? tr('Магазин · всё время') : tr('Магазин · {0}', [monthTitle(month)]),
      itemTest: itemTest,
      test: (r) =>
          normName(r.store) == key &&
          (month == null || sameMonth(r.date, month)) &&
          (itemTest == null || r.items.any(itemTest)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final c = AppColors.of(context);
        final list = store.receipts.where(test).toList()
          ..sort((a, b) {
            final d = b.date.compareTo(a.date);
            return d != 0 ? d : b.id.compareTo(a.id);
          });
        var total = 0.0;
        var qty = 0.0;
        double? minU, maxU;
        for (final r in list) {
          for (final it in r.items) {
            if (itemTest == null || itemTest!(it)) {
              total += it.sum * r.rate;
              if (itemTest != null && it.sum > 0) {
                final q = it.qty > 0 ? it.qty : 1;
                qty += q;
                final u = it.sum * r.rate / q;
                if (minU == null || u < minU) minU = u;
                if (maxU == null || u > maxU) maxU = u;
              }
            }
          }
        }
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
                            Text(title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                            if (subtitle != null)
                              Text(subtitle!, style: TextStyle(fontSize: 13, color: c.muted)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: [
                      Panel(
                        radius: 24,
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(tr('Всего'), style: TextStyle(fontSize: 13, color: c.muted)),
                            const SizedBox(height: 4),
                            Text('${money(total)} $baseSym',
                                style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            Text(tr('Чеков: {0}.', [list.length]),
                                style: TextStyle(fontSize: 13, color: c.muted)),
                            if (itemTest != null && qty > 0) ...[
                              const SizedBox(height: 4),
                              Text(
                                tr('Куплено: {0} шт. · в среднем {1} за шт.',
                                    [qtyStr(qty), '${money(total / qty)} $baseSym']),
                                style: TextStyle(fontSize: 13, color: c.muted),
                              ),
                              if (minU != null && maxU != null && (maxU - minU) > 0.01)
                                Text(
                                  tr('Цена за шт.: от {0} до {1}',
                                      ['${money(minU)} $baseSym', '${money(maxU)} $baseSym']),
                                  style: TextStyle(fontSize: 13, color: c.muted),
                                ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (list.isEmpty)
                        Panel(child: Text(tr('Чеков пока нет.'), style: TextStyle(color: c.muted)))
                      else
                        Panel(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                          child: Column(
                            children: [
                              for (var i = 0; i < list.length; i++)
                                ReceiptTile(receipt: list[i], last: i == list.length - 1),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

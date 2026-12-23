import 'package:flutter/material.dart';

import '../analysis.dart';
import '../format.dart';
import '../i18n.dart';
import '../models.dart';
import '../stats.dart';
import '../store.dart';
import '../theme.dart';
import 'charts.dart';
import 'receipts_page.dart';
import 'summary_widgets.dart';
import 'widgets.dart';

/// Сводка за день или неделю: итог и сравнение, куда ушли деньги,
/// что изменилось, магазины, цифры, новое, чеки.
class PeriodSummaryPage extends StatelessWidget {
  final DateTime from;
  final DateTime to; // включительно
  final bool week;

  const PeriodSummaryPage._(this.from, this.to, this.week);

  factory PeriodSummaryPage.day(DateTime d) {
    final day = DateTime(d.year, d.month, d.day);
    return PeriodSummaryPage._(day, day, false);
  }

  factory PeriodSummaryPage.week(DateTime anyDay) {
    final m = weekStart(anyDay);
    return PeriodSummaryPage._(m, addDays(m, 6), true);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final c = AppColors.of(context);
        final all = store.receipts;
        final cur = makeSlice(inRange(all, from, to));
        final len = week ? 7 : 1;
        final prevFrom = addDays(from, -len);
        final prev = makeSlice(inRange(all, prevFrom, addDays(from, -1)));

        // Средняя неделя за 8 предыдущих / средний день текущего месяца
        double avg;
        String avgLabel;
        if (week) {
          // делим только на недели, когда учёт уже вёлся
          final first = firstSpendDay(all);
          final weeks = first == null ? 0 : (from.difference(first).inDays / 7).floor().clamp(0, 8);
          final s8 = makeSlice(inRange(all, addDays(from, -7 * weeks), addDays(from, -1)));
          avg = weeks > 0 ? s8.total / weeks : -1;
          avgLabel = weeks >= 8 ? tr('Средняя неделя за 2 месяца') : tr('Средняя неделя за {0} нед.', [weeks]);
        } else {
          final mStart = DateTime(from.year, from.month, 1);
          final today = DateTime.now();
          final mEnd = sameMonth(today, from) ? DateTime(today.year, today.month, today.day) : DateTime(from.year, from.month, daysIn(from));
          final first = firstSpendDay(all);
          final start = first != null && first.isAfter(mStart) ? first : mStart;
          final sm = makeSlice(inRange(all, start, mEnd));
          final n = mEnd.difference(start).inDays + 1;
          avg = n > 0 ? sm.total / n : -1;
          avgLabel = tr('Средний день месяца');
        }

        final title = week ? tr('Неделя {0} – {1}', [dateShort(from), dateShort(to)]) : dateStr(from);
        final subtitle = week ? tr('Итоги недели') : '${tr(kWeekdaysShort[from.weekday - 1])} · ${tr('Итоги дня')}';
        final out = <Widget>[];

        out.add(heroPanel(c, week ? tr('Потрачено за неделю') : tr('Потрачено за день'), cur.total, [
          deltaLine(c, cur.total, prev.total, week ? tr('Прошлая неделя') : tr('Вчера')),
          if (avg >= 0) deltaLine(c, cur.total, avg, avgLabel),
        ]));

        if (cur.receiptCount == 0) {
          out.add(const SizedBox(height: 16));
          out.add(Panel(child: Text(week ? tr('На этой неделе трат не записано.') : tr('В этот день трат нет. 👍'),
              style: TextStyle(color: c.muted))));
          return SummaryScaffold(title: title, subtitle: subtitle, children: out);
        }

        // По дням недели
        if (week) {
          final days = [for (var i = 0; i < 7; i++) addDays(from, i)];
          final vals = [for (final d in days) cur.byDay[dateKey(d)] ?? 0.0];
          final noSpend = vals.where((v) => v <= 0).length;
          out.addAll(section(
            tr('По дням'),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LabeledBars(
                    labels: [for (final d in days) tr(kWeekdaysShort[d.weekday - 1])],
                    bars: [for (final v in vals) [BarPart(c.accent, v)]],
                    highlight: vals.indexOf(vals.reduce((a, b) => a > b ? a : b)),
                    height: 90,
                    onTap: (i) {
                      if (vals[i] > 0) openPage(context, PeriodSummaryPage.day(days[i]));
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    noSpend > 0 ? tr('Дней без трат: {0}. Нажмите на день, чтобы открыть его итоги.', [noSpend])
                        : tr('Траты были каждый день. Нажмите на день, чтобы открыть его итоги.'),
                    style: TextStyle(fontSize: 12, color: c.muted),
                  ),
                ],
              ),
            ),
          ));
        }

        out.addAll(section(tr('Куда ушли деньги'), groupsBlock(context, c, cur, prev, month: from),
            hint: week ? tr('Справа — разница с прошлой неделей.') : tr('Справа — разница со вчерашним днём.'), c: c));

        if (week && prev.total > 0) {
          out.addAll(section(tr('Что изменилось'), changesBlock(context, c, cur, prev, month: from),
              hint: tr('Группы, где разница с прошлой неделей больше всего.'), c: c));
        }

        out.addAll(section(week ? tr('Самые большие траты недели') : tr('Что куплено'),
            itemsBlock(context, c, cur.itemsBySum, max: week ? 7 : 30, month: from)));

        final fresh = newItems(cur, all, from);
        // если впервые куплено вообще всё — это тот же список, что и выше
        if (fresh.isNotEmpty && fresh.length < cur.itemsBySum.length) {
          out.addAll(section(tr('Купили впервые'), itemsBlock(context, c, fresh, max: 6, month: from),
              hint: tr('Этих товаров раньше не было ни в одном чеке.'), c: c));
        }

        out.addAll(section(tr('Магазины'), storesBlock(context, c, cur, month: from)));

        out.addAll(section(
          tr('В цифрах'),
          factsGrid(c, [
            (tr('чеков'), '${cur.receiptCount}'),
            (tr('средний чек'), '${money(cur.avgReceipt)} $baseSym'),
            (tr('позиций куплено'), '${cur.items.values.fold<int>(0, (a, b) => a + b.count)}'),
            (tr('разных магазинов'), '${cur.stores.length}'),
          ]),
        ));

        // самый дорогой чек и так виден, если он среди первых чеков списка ниже
        final big = cur.biggest;
        if (cur.receiptCount > 1 && big != null && !cur.receipts.take(5).any((r) => r.id == big.id)) {
          out.addAll(section(tr('Самый дорогой чек'), biggestReceipt(context, c, cur)));
        }

        out.addAll(receiptsBlock(
          context,
          c,
          cur,
          ReceiptsPage(
            title: title,
            test: (r) => !r.date.isBefore(from) && !r.date.isAfter(to),
          ),
        ));

        return SummaryScaffold(title: title, subtitle: subtitle, children: out);
      },
    );
  }
}

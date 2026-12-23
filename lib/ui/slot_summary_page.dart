import 'package:flutter/material.dart';

import '../analysis.dart';
import '../format.dart';
import '../i18n.dart';
import '../models.dart';
import '../stats.dart';
import '../store.dart';
import '../theme.dart';
import 'items_page.dart';
import 'period_summary_page.dart';
import 'receipts_page.dart';
import 'summary_widgets.dart';

/// Сводка по дню недели или времени суток за период: чем эти траты
/// отличаются от остальных, что и где покупаете в это время.
class SlotSummaryPage extends StatelessWidget {
  final DateTime from;
  final DateTime to;

  /// 1–7 — день недели; иначе null.
  final int? weekday;

  /// 0–3 — время суток; иначе null.
  final int? daypart;

  const SlotSummaryPage.weekday(this.weekday, this.from, this.to, {super.key}) : daypart = null;
  const SlotSummaryPage.daypart(this.daypart, this.from, this.to, {super.key}) : weekday = null;

  bool _inSlot(Receipt r) => weekday != null
      ? r.date.weekday == weekday
      : (r.minutes != null && daypartOf(r.minutes!) == daypart);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final c = AppColors.of(context);
        final period = inRange(store.receipts, from, to).toList();
        final base = weekday != null ? period : period.where((r) => r.minutes != null).toList();
        final inS = base.where(_inSlot).toList();
        final rest = base.where((r) => !_inSlot(r)).toList();
        final s = makeSlice(inS);
        final o = makeSlice(rest);
        final title = cap(weekday != null ? tr(kWeekdaysAcc[weekday! - 1]) : tr(kDayparts[daypart!]));
        final sub = tr('Период: {0}', ['${dateShort(from)} – ${dateShort(to)}']);
        final out = <Widget>[];

        // Среднее за такой день против остальных дней
        if (weekday != null) {
          var nIn = 0, nOut = 0;
          for (var d = from; !d.isAfter(to); d = DateTime(d.year, d.month, d.day + 1)) {
            if (d.weekday == weekday) {
              nIn++;
            } else {
              nOut++;
            }
          }
          final avgIn = nIn > 0 ? s.total / nIn : 0.0;
          final avgOut = nOut > 0 ? o.total / nOut : 0.0;
          out.add(heroPanel(c, tr('В среднем за такой день'), avgIn, [
            deltaLine(c, avgIn, avgOut, tr('Другие дни в среднем')),
            Text(tr('Всего за период: {0} · дней: {1}', ['${money(s.total)} $baseSym', nIn]),
                style: TextStyle(fontSize: 13, color: c.muted)),
          ]));
        } else {
          final share = (s.total + o.total) > 0 ? s.total / (s.total + o.total) * 100 : 0;
          out.add(heroPanel(c, tr('Потрачено в это время'), s.total, [
            Text(tr('{0} % трат с известным временем · средний чек {1}, в другое время {2}', [
              share.round(),
              '${money(s.avgReceipt)} $baseSym',
              '${money(o.avgReceipt)} $baseSym',
            ]), style: TextStyle(fontSize: 13, color: c.muted, height: 1.35)),
          ]));
        }

        if (s.receiptCount == 0) {
          return SummaryScaffold(title: title, subtitle: sub, children: out);
        }

        // Чем отличается: доля группы здесь против доли в остальное время
        final diffs = <(String, double, double)>[];
        for (final g in {...s.groups.keys, ...o.groups.keys}) {
          final a = s.total > 0 ? (s.groups[g] ?? 0) / s.total * 100 : 0.0;
          final b = o.total > 0 ? (o.groups[g] ?? 0) / o.total * 100 : 0.0;
          if (a - b >= 3) diffs.add((g, a, b));
        }
        diffs.sort((x, y) => (y.$2 - y.$3).compareTo(x.$2 - x.$3));
        if (diffs.isNotEmpty) {
          out.addAll(section(
            weekday != null ? tr('Чем этот день отличается') : tr('Чем это время отличается'),
            listPanel([
              for (var i = 0; i < diffs.length && i < 5; i++)
                amountRow(
                  context,
                  c,
                  title: groupById(diffs[i].$1).name,
                  subtitle: tr('{0} % трат здесь · {1} % в остальное время', [diffs[i].$2.round(), diffs[i].$3.round()]),
                  value: '+${(diffs[i].$2 - diffs[i].$3).round()} %',
                  valueNoteColor: c.warn,
                  color: groupById(diffs[i].$1).color,
                  onTap: () => openPage(context, ItemsPage.group(groupById(diffs[i].$1))),
                  last: i == diffs.length - 1 || i == 4,
                ),
            ]),
            hint: tr('Группы, на которые в это время уходит заметно бо́льшая доля денег, чем обычно.'),
            c: c,
          ));
        }

        out.addAll(section(tr('Что покупаете чаще всего'), itemsBlock(context, c, s.itemsByCount, byCount: true)));
        out.addAll(section(tr('Куда ходите'), storesBlock(context, c, s)));

        if (weekday != null) {
          final days = s.byDay.entries.toList()..sort((a, b) => b.key.compareTo(a.key));
          out.addAll(section(
            tr('Дни'),
            listPanel([
              for (var i = 0; i < days.length; i++)
                amountRow(
                  context,
                  c,
                  title: dateStr(DateTime.parse(days[i].key)),
                  value: '${money(days[i].value)} $baseSym',
                  onTap: () => openPage(context, PeriodSummaryPage.day(DateTime.parse(days[i].key))),
                  last: i == days.length - 1,
                ),
            ]),
          ));
        } else {
          out.addAll(receiptsBlock(context, c, s,
              ReceiptsPage(title: title, subtitle: sub, test: (r) => _inSlot(r) && inRange([r], from, to).isNotEmpty)));
        }
        return SummaryScaffold(title: title, subtitle: sub, children: out);
      },
    );
  }
}

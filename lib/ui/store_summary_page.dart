import 'package:flutter/material.dart';

import '../analysis.dart';
import '../format.dart';
import '../i18n.dart';
import '../models.dart';
import '../stats.dart';
import '../store.dart';
import '../theme.dart';
import 'charts.dart';
import 'items_page.dart';
import 'receipts_page.dart';
import 'summary_widgets.dart';
import 'widgets.dart';

/// Сводка по магазину: сколько и как часто, что здесь берёшь,
/// где этот магазин дешевле или дороже других, когда ходишь.
class StoreSummaryPage extends StatelessWidget {
  /// Название магазина ('' — чеки без названия).
  final String name;

  /// Месяц, из которого открыли сводку; null — текущий.
  final DateTime? month;
  const StoreSummaryPage({super.key, required this.name, this.month});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final c = AppColors.of(context);
        final key = storeKey(name);
        final all = store.receipts;
        final here = all.where((r) => storeKey(r.store) == key).toList();
        final s = makeSlice(here);
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final thisM = month == null ? DateTime(now.year, now.month) : DateTime(month!.year, month!.month);
        final isCur = sameMonth(thisM, now);
        final lastM = DateTime(thisM.year, thisM.month - 1);
        final sM = makeSlice(here.where((r) => sameMonth(r.date, thisM)));
        // неполный текущий месяц сравниваем с теми же днями прошлого
        final sL = makeSlice(here.where((r) => isCur ? inPrevMonthUpToToday(r, lastM, today) : sameMonth(r.date, lastM)));
        final monthAll = makeSlice(all.where((r) => sameMonth(r.date, thisM)));
        final everything = makeSlice(all);
        final title = storeTitle(name);
        final out = <Widget>[];

        out.add(heroPanel(c, isCur ? tr('Здесь в этом месяце') : tr('Здесь: {0}', [monthTitle(thisM)]), sM.total, [
          deltaLine(c, sM.total, sL.total, isCur ? tr('Прошлый месяц к этому числу') : tr('Прошлый месяц')),
          if (monthAll.total > 0)
            Text(tr('Это {0} % всех ваших трат за месяц.', [(sM.total / monthAll.total * 100).round()]),
                style: TextStyle(fontSize: 13, color: c.muted)),
        ]));

        if (s.receiptCount == 0) {
          return SummaryScaffold(title: title, subtitle: tr('Магазин'), children: out);
        }

        // Частота: походы за последние 8 недель (или с начала учёта, если он моложе)
        final eightW = here.where((r) => !r.date.isAfter(today) && today.difference(r.date).inDays < 56).length;
        final first = here.map((r) => r.date).reduce((a, b) => a.isBefore(b) ? a : b);
        final start = firstSpendDay(all) ?? first;
        final weeks = (today.difference(start).inDays + 1).clamp(7, 56) / 7;
        out.addAll(section(
          tr('В цифрах'),
          factsGrid(c, [
            (tr('походов в неделю (последние 2 месяца)'), (eightW / weeks).toStringAsFixed(1).replaceAll('.', ',')),
            (tr('средний чек здесь · у вас в целом {0}', ['${money(everything.avgReceipt)} $baseSym']),
                '${money(s.avgReceipt)} $baseSym'),
            (tr('потрачено здесь за всё время'), '${money(s.total)} $baseSym'),
            (tr('первый чек отсюда'), dateStr(first)),
          ]),
        ));

        // 12 месяцев
        final months = [for (var i = 11; i >= 0; i--) DateTime(thisM.year, thisM.month - i)];
        final byM = [for (final m in months) here.where((r) => sameMonth(r.date, m)).fold<double>(0, (a, r) => a + r.totalBase)];
        out.addAll(section(
          tr('По месяцам'),
          Panel(
            child: LabeledBars(
              labels: [for (final m in months) monthShort(m)],
              bars: [for (final v in byM) [BarPart(c.accent, v)]],
              highlight: 11,
              height: 90,
              onTap: (i) {
                if (byM[i] > 0) openPage(context, ReceiptsPage.store(name, month: months[i]));
              },
            ),
          ),
        ));

        out.addAll(section(tr('Что вы здесь берёте чаще всего'), itemsBlock(context, c, s.itemsByCount, byCount: true, max: 8, month: month)));

        final end = isCur ? today : DateTime(thisM.year, thisM.month, daysIn(thisM));
        final recent = makeSlice(here.where((r) => !r.date.isAfter(end) && end.difference(r.date).inDays < 90));
        if (recent.total > 0) {
          out.addAll(section(tr('На что здесь уходят деньги'), groupsBlock(context, c, recent, null, month: month),
              hint: tr('За последние 3 месяца.'), c: c));
        }

        // Сравнение цен с другими магазинами
        final cmp = _compare(all, key, s);
        if (cmp.isNotEmpty) {
          final cheaper = cmp.where((e) => e.diff < 0).toList()..sort((a, b) => a.diff.compareTo(b.diff));
          final dearer = cmp.where((e) => e.diff > 0).toList()..sort((a, b) => b.diff.compareTo(a.diff));
          Widget rows(List<_Cmp> l, bool good) => listPanel([
                for (var i = 0; i < l.length && i < 6; i++)
                  amountRow(
                    context,
                    c,
                    title: l[i].name,
                    subtitle: tr('здесь {0} · {1}: {2}', [
                      '${money(l[i].here)} $baseSym',
                      l[i].otherStore,
                      '${money(l[i].other)} $baseSym',
                    ]),
                    value: '${l[i].diff > 0 ? '+' : '−'}${(l[i].diff.abs() / l[i].other * 100).round()} %',
                    valueNote: tr('за шт.'),
                    valueNoteColor: good ? c.good : c.warn,
                    onTap: () => openPage(context, ItemsPage.product(l[i].key, l[i].name, month: month)),
                    last: i == l.length - 1 || i == 5,
                  ),
              ]);
          if (cheaper.isNotEmpty) {
            out.addAll(section(tr('Здесь дешевле, чем в других магазинах'), rows(cheaper, true),
                hint: tr('Средняя цена за штуку здесь и в самом дешёвом другом магазине.'), c: c));
          }
          if (dearer.isNotEmpty) {
            out.addAll(section(tr('Здесь дороже'), rows(dearer, false),
                hint: tr('Эти товары выгоднее брать в другом месте.'), c: c));
          }
        }

        // Когда ходите
        final wd = List<int>.filled(7, 0);
        final dp = List<int>.filled(4, 0);
        var withTime = 0;
        for (final r in here) {
          wd[r.date.weekday - 1]++;
          if (r.minutes != null) {
            dp[daypartOf(r.minutes!)]++;
            withTime++;
          }
        }
        var bw = 0;
        for (var i = 1; i < 7; i++) {
          if (wd[i] > wd[bw]) bw = i;
        }
        var bd = 0;
        for (var i = 1; i < 4; i++) {
          if (dp[i] > dp[bd]) bd = i;
        }
        out.addAll(section(
          tr('Когда вы сюда ходите'),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LabeledBars(
                  labels: [for (final d in kWeekdaysShort) tr(d)],
                  bars: [for (final v in wd) [BarPart(c.accent, v.toDouble())]],
                  highlight: bw,
                  height: 70,
                ),
                const SizedBox(height: 8),
                Text(
                  withTime > 0
                      ? tr('Чаще всего {0}, обычно {1}.', [tr(kWeekdaysAcc[bw]), tr(kDaypartAdverbs[bd])])
                      : tr('Чаще всего {0}.', [tr(kWeekdaysAcc[bw])]),
                  style: TextStyle(fontSize: 13, color: c.muted),
                ),
              ],
            ),
          ),
        ));

        out.addAll(receiptsBlock(context, c, s, ReceiptsPage.store(name)));
        return SummaryScaffold(title: title, subtitle: tr('Магазин'), children: out);
      },
    );
  }

  /// Товары, купленные и здесь, и в других магазинах: средняя цена за штуку.
  List<_Cmp> _compare(List<Receipt> all, String key, Slice here) {
    final other = <String, Map<String, List<double>>>{}; // товар → магазин → [сумма, кол-во]
    final storeNames = <String, String>{};
    for (final r in all) {
      final sk = storeKey(r.store);
      if (sk == key || sk.isEmpty) continue;
      storeNames[sk] = r.store;
      for (final it in r.items) {
        if (!here.items.containsKey(it.key) || it.sum <= 0 || it.cat == 'oth_pfand') continue;
        final m = other.putIfAbsent(it.key, () => {});
        final v = m.putIfAbsent(sk, () => [0, 0]);
        v[0] += it.sum * r.rate;
        v[1] += it.qty > 0 ? it.qty : 1;
      }
    }
    final out = <_Cmp>[];
    other.forEach((k, m) {
      String? best;
      double bestUnit = 0;
      m.forEach((sk, v) {
        final u = v[0] / v[1];
        if (best == null || u < bestUnit) {
          best = sk;
          bestUnit = u;
        }
      });
      final h = here.items[k]!;
      if (best == null || bestUnit <= 0 || (h.unit - bestUnit).abs() < 0.02) return;
      out.add(_Cmp(k, h.name, h.unit, storeNames[best]!, bestUnit));
    });
    return out;
  }
}

class _Cmp {
  final String key;
  final String name;
  final double here;
  final String otherStore;
  final double other;
  _Cmp(this.key, this.name, this.here, this.otherStore, this.other);
  double get diff => here - other;
}

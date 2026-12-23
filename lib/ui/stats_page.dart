import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../stats.dart';
import '../store.dart';
import '../theme.dart';
import 'charts.dart';
import 'items_page.dart';
import 'slot_summary_page.dart';
import 'store_summary_page.dart';
import 'motion.dart';
import 'widgets.dart';
import '../i18n.dart';

class StatsPage extends StatelessWidget {
  const StatsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final c = AppColors.of(context);
        final month = store.month;
        final st = computeMonth(store.receipts, month);

        final children = <Widget>[
          MonthBar(
            caption: tr('Статистика'),
            month: month,
            onPrev: () => store.shiftMonth(-1),
            onNext: store.canGoNext ? () => store.shiftMonth(1) : null,
          ),
          const SizedBox(height: 16),
        ];

        if (st.receiptCount == 0) {
          children.add(Panel(
            child: Text(
              tr('В этом месяце трат пока нет.'),
              style: TextStyle(color: c.muted),
            ),
          ));
        } else {
          children.addAll(_content(context, c, st, month));
        }

        return SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            children: staggered(children),
          ),
        );
      },
    );
  }

  List<Widget> _content(
      BuildContext context, AppColors c, MonthStats st, DateTime month) {
    final cats = st.byGroup.entries.where((e) => e.value > 0).toList();
    cats.sort((a, b) => b.value.compareTo(a.value));
    var posTotal = 0.0;
    for (final e in cats) {
      posTotal += e.value;
    }
    final insights = buildInsights(store.receipts, month);
    final prevMonth = DateTime(month.year, month.month - 1);
    final now = DateTime.now();
    final isCur = sameMonth(month, now);
    // Месяц ещё идёт — сравниваем с теми же днями прошлого (1–сегодня),
    // иначе в начале месяца всё выглядит как «−80 %».
    final prev = computeMonth(
        isCur
            ? store.receipts.where((r) => !sameMonth(r.date, prevMonth) || r.date.day <= now.day).toList()
            : store.receipts,
        prevMonth);
    final changes = catChanges(st, prev);

    final out = <Widget>[];

    // Кольцо и легенда
    out.add(Panel(
      radius: 24,
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          SizedBox(
            width: 200,
            height: 200,
            child: Stack(
              alignment: Alignment.center,
              children: [
                GrowIn(
                  key: ValueKey('donut-${month.year}-${month.month}'),
                  ms: 900,
                  builder: (context, t) => CustomPaint(
                    size: const Size(200, 200),
                    painter: DonutPainter(
                      cats.map((e) => e.value).toList(),
                      cats.map((e) => groupById(e.key).color).toList(),
                      c.card2,
                      26,
                      t,
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(tr('Всего'), style: TextStyle(fontSize: 12, color: c.muted)),
                    const SizedBox(height: 2),
                    AnimatedNumber(
                      value: st.total,
                      format: (v) => '${money(v)} $baseSym',
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                    ),
                    if (prev.total > 0) ...[
                      const SizedBox(height: 2),
                      DeltaBadge(pctChange(prev.total, st.total)),
                      if (isCur)
                        Text(tr('к тому же периоду прошлого месяца'),
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 10, color: c.muted)),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const SizedBox(height: 4),
          Text(
            tr('Нажмите на группу, чтобы увидеть подробности'),
            style: TextStyle(fontSize: 12, color: c.muted),
          ),
          const SizedBox(height: 8),
          for (final e in cats)
            _GroupRow(
              // ключ с месяцем: при листании месяцев раскрытая строка не
              // «переезжает» на другую группу
              key: ValueKey('${month.year}-${month.month}-${e.key}'),
              month: month,
              group: groupById(e.key),
              sum: e.value,
              share: posTotal > 0 ? e.value / posTotal : 0,
              prevSum: prev.byGroup[e.key] ?? 0,
              prevByCat: prev.byCat,
              hasPrev: prev.total > 0,
              subs: (st.byCat.entries
                      .where((s) => catById(s.key).groupId == e.key && s.value != 0)
                      .toList()
                    ..sort((a, b) => b.value.compareTo(a.value))),
            ),
        ],
      ),
    ));

    // Изменения к прошлому месяцу
    if (prev.total > 0 && changes.isNotEmpty) {
      final shown = changes.take(6).toList();
      out.add(const SizedBox(height: 20));
      out.add(SectionTitle(tr('Изменения по сравнению с прошлым месяцем')));
      out.add(const SizedBox(height: 12));
      out.add(Panel(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Column(
          children: [
            for (var i = 0; i < shown.length; i++)
              Tap(
                radius: 16,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ItemsPage.category(catById(shown[i].cat), month: month))),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  decoration: BoxDecoration(
                    border: i == shown.length - 1
                        ? null
                        : Border(bottom: BorderSide(color: c.line)),
                  ),
                  child: Row(
                    children: [
                      Dot(catById(shown[i].cat).color),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(catById(shown[i].cat).name,
                                style: const TextStyle(
                                    fontSize: 14, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            Text(
                              '${money(shown[i].before)} $baseSym → ${money(shown[i].now)} $baseSym',
                              style: TextStyle(fontSize: 12, color: c.muted),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        signedMoney(shown[i].diff),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: shown[i].diff > 0 ? kUpRed : c.good,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ));
    }

    // Где можно сэкономить
    out.add(const SizedBox(height: 20));
    out.add(SectionTitle(tr('Где можно сэкономить')));
    out.add(const SizedBox(height: 12));
    if (insights.isEmpty) {
      out.add(Panel(
        child: Text(
          tr('Подсказки появятся, когда накопится несколько чеков: здесь будут повторяющиеся мелкие траты, разница цен между магазинами и подорожания.'),
          style: TextStyle(fontSize: 14, height: 1.45, color: c.muted),
        ),
      ));
    } else {
      for (final ins in insights) {
        final Widget Function()? target = ins.productKey != null
            ? () => ItemsPage.product(ins.productKey!, ins.productName ?? ins.title, month: month)
            : ins.groupId != null
                ? () => ItemsPage.group(groupById(ins.groupId!), month: month)
                : null;
        out.add(Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Tap(
            radius: 20,
            onTap: target == null
                ? null
                : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => target())),
            child: Panel(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ins.title,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        ins.text,
                        style: TextStyle(fontSize: 13, height: 1.45, color: c.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: c.card2,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    ins.badge,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: ins.good ? c.good : c.warn,
                    ),
                  ),
                ),
              ],
            ),
          ),
          ),
        ));
      }
    }

    out.addAll(_yearSection(context, c, month));
    out.addAll(_patternSection(context, c, month));

    // Самые большие траты
    if (st.topItems.isNotEmpty) {
      out.add(const SizedBox(height: 8));
      out.add(SectionTitle(tr('Самые большие траты')));
      out.add(const SizedBox(height: 12));
      out.add(Panel(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(
          children: [
            for (var i = 0; i < st.topItems.length; i++)
              Tap(
                onTap: st.topItems[i].key == null
                    ? null
                    : () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => ItemsPage.product(st.topItems[i].key!, st.topItems[i].name, month: month))),
                child: Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  border: i == st.topItems.length - 1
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
                            st.topItems[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            tr('покупок: {0}', [st.topItems[i].count]),
                            style: TextStyle(fontSize: 13, color: c.muted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${money(st.topItems[i].sum)} $baseSym',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    Icon(Icons.chevron_right, size: 18, color: c.muted),
                  ],
                ),
              ),
              ),
          ],
        ),
      ));
    }

    // По магазинам
    if (st.stores.isNotEmpty) {
      var maxStore = 0.0;
      for (final s in st.stores) {
        if (s.sum > maxStore) maxStore = s.sum;
      }
      out.add(const SizedBox(height: 20));
      out.add(SectionTitle(tr('По магазинам')));
      out.add(const SizedBox(height: 12));
      out.add(Panel(
        child: Column(
          children: [
            for (final s in st.stores)
              Tap(
                onTap: s.key == null
                    ? null
                    : () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => StoreSummaryPage(name: s.name, month: month))),
                child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            s.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text(
                          '${money(s.sum)} $baseSym',
                          style: TextStyle(fontSize: 14, color: c.muted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ShareBar(
                      fraction: maxStore > 0 ? s.sum / maxStore : 0,
                      color: c.accent,
                      height: 8,
                    ),
                  ],
                ),
              ),
              ),
          ],
        ),
      ));
    }
    return out;
  }
}


List<Widget> _yearSection(BuildContext context, AppColors c, DateTime month) {
  final y = computeYear(store.receipts, month);
  var sum = 0.0;
  var nonEmpty = 0;
  for (final m in y.byGroup) {
    var t = 0.0;
    m.forEach((_, v) => t += v);
    if (t > 0) nonEmpty++;
    sum += t;
  }
  if (nonEmpty < 2) return [];
  final avg = sum / nonEmpty;
  return [
    const SizedBox(height: 20),
    SectionTitle(tr('За 12 месяцев')),
    const SizedBox(height: 12),
    Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('В среднем {0} € в месяц · нажмите на столбик, чтобы открыть месяц', [money(avg)]),
            style: TextStyle(fontSize: 12, color: c.muted),
          ),
          const SizedBox(height: 14),
          LabeledBars(
            labels: [for (final m in y.months) monthShort(m)],
            bars: [
              for (final m in y.byGroup)
                [
                  for (final g in kGroups)
                    if ((m[g.id] ?? 0) > 0) BarPart(g.color, m[g.id]!),
                ],
            ],
            highlight: 11,
            onTap: (i) => store.setMonth(y.months[i]),
          ),
        ],
      ),
    ),
  ];
}

List<Widget> _patternSection(BuildContext context, AppColors c, DateTime month) {
  final p = computePatterns(store.receipts, month);
  var wdMax = -1;
  for (var i = 0; i < 7; i++) {
    if (p.weekdayAvg[i] > 0 && (wdMax < 0 || p.weekdayAvg[i] > p.weekdayAvg[wdMax])) {
      wdMax = i;
    }
  }
  if (wdMax < 0) return [];
  final period = '${dateShort(p.from)} – ${dateShort(p.to)}';
  final topG = p.weekdayTopGroup[wdMax];
  final out = <Widget>[
    const SizedBox(height: 20),
    SectionTitle(tr('По дням недели')),
    const SizedBox(height: 12),
    Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(children: [
              TextSpan(text: tr('Больше всего вы тратите {0}: ', [tr(kWeekdaysAcc[wdMax])])),
              TextSpan(
                text: tr('в среднем {0} €', [money(p.weekdayAvg[wdMax])]),
                style: TextStyle(fontWeight: FontWeight.w700, color: c.text),
              ),
              if (topG != null)
                TextSpan(text: tr(', чаще всего — {0}', [groupById(topG).name.toLowerCase()])),
              TextSpan(text: tr('. Период: {0}.', [period])),
            ]),
            style: TextStyle(fontSize: 13, height: 1.4, color: c.muted),
          ),
          const SizedBox(height: 14),
          LabeledBars(
            labels: [for (final d in kWeekdaysShort) tr(d)],
            bars: [for (final v in p.weekdayAvg) [BarPart(c.accent, v)]],
            highlight: wdMax,
            height: 90,
            onTap: (i) {
              if (p.weekdayAvg[i] <= 0) return;
              Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => SlotSummaryPage.weekday(i + 1, p.from, p.to),
              ));
            },
          ),
        ],
      ),
    ),
  ];

  // Время суток
  var timeTotal = 0.0;
  var dpMax = 0;
  for (var i = 0; i < 4; i++) {
    timeTotal += p.dayparts[i];
    if (p.dayparts[i] > p.dayparts[dpMax]) dpMax = i;
  }
  out.add(const SizedBox(height: 20));
  out.add(SectionTitle(tr('По времени суток')));
  out.add(const SizedBox(height: 12));
  if (p.withTime == 0) {
    out.add(Panel(
      child: Text(
        tr('Время покупки теперь читается с чека. Здесь появится картина, когда накопятся новые чеки.'),
        style: TextStyle(fontSize: 13, height: 1.4, color: c.muted),
      ),
    ));
    return out;
  }
  out.add(Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < 4; i++)
          Tap(
            onTap: p.dayparts[i] <= 0
                ? null
                : () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => SlotSummaryPage.daypart(i, p.from, p.to),
                    )),
            child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(
                            text: tr(kDayparts[i]),
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: c.text),
                          ),
                          TextSpan(text: '  ${kDaypartHints[i]}'),
                        ]),
                        style: TextStyle(fontSize: 12, color: c.muted),
                      ),
                    ),
                    Text(
                      '${timeTotal > 0 ? (p.dayparts[i] / timeTotal * 100).round() : 0}%  ·  ${money(p.dayparts[i])} $baseSym',
                      style: TextStyle(fontSize: 13, color: c.muted),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ShareBar(
                  fraction: p.dayparts[dpMax] > 0 ? p.dayparts[i] / p.dayparts[dpMax] : 0,
                  color: i == dpMax ? c.accent : withA(c.accent, 0.5),
                  height: 8,
                ),
              ],
            ),
          ),
          ),
        if (p.withoutTime > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              tr('Чеков без времени (не учтены): {0}.', [p.withoutTime]),
              style: TextStyle(fontSize: 12, color: c.muted),
            ),
          ),
      ],
    ),
  ));
  return out;
}

/// Строка группы в статистике; по нажатию раскрывает подкатегории.
class _GroupRow extends StatefulWidget {
  final Group group;
  final double sum;
  final double share;
  final List<MapEntry<String, double>> subs;
  final double prevSum;
  final Map<String, double> prevByCat;
  final bool hasPrev;
  final DateTime month;

  const _GroupRow({
    super.key,
    required this.month,
    required this.group,
    required this.sum,
    required this.share,
    required this.subs,
    required this.prevSum,
    required this.prevByCat,
    required this.hasPrev,
  });

  @override
  State<_GroupRow> createState() => _GroupRowState();
}

class _GroupRowState extends State<_GroupRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final g = widget.group;
    var maxSub = 0.0;
    for (final s in widget.subs) {
      if (s.value > maxSub) maxSub = s.value;
    }
    return Column(
      children: [
        Tap(
          radius: 12,
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Row(
              children: [
                Dot(g.color),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    g.name,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
                SizedBox(
                  width: 44,
                  child: Text(
                    '${(widget.share * 100).round()}%',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 13, color: c.muted),
                  ),
                ),
                SizedBox(
                  width: 88,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${money(widget.sum)} $baseSym',
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      if (widget.hasPrev) DeltaBadge(pctChange(widget.prevSum, widget.sum)),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                AnimatedRotation(
                  turns: _open ? 0.5 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Icon(Icons.expand_more, size: 20, color: c.muted),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          alignment: Alignment.topCenter,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Container(
                  margin: const EdgeInsets.only(left: 6, bottom: 8),
                  padding: const EdgeInsets.only(left: 14),
                  decoration: BoxDecoration(
                    border: Border(left: BorderSide(color: g.color, width: 2)),
                  ),
                  child: Column(
                    children: [
                      for (final s in widget.subs)
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => ItemsPage.category(catById(s.key), month: widget.month))),
                          child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      catById(s.key).name,
                                      style: const TextStyle(fontSize: 14),
                                    ),
                                  ),
                                  if (widget.hasPrev) ...[
                                    DeltaBadge(pctChange(
                                        widget.prevByCat[s.key] ?? 0, s.value)),
                                    const SizedBox(width: 10),
                                  ],
                                  Text(
                                    '${money(s.value)} $baseSym',
                                    style: const TextStyle(
                                        fontSize: 14, fontWeight: FontWeight.w600),
                                  ),
                                  Icon(Icons.chevron_right, size: 16, color: c.muted),
                                ],
                              ),
                              const SizedBox(height: 5),
                              ShareBar(
                                fraction: maxSub > 0 && s.value > 0 ? s.value / maxSub : 0,
                                color: g.color,
                              ),
                            ],
                          ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

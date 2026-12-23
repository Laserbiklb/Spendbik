import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../search.dart';
import '../store.dart';
import '../theme.dart';
import 'charts.dart';
import 'receipt_editor.dart';
import 'receipts_page.dart';
import 'summary_widgets.dart';
import '../analysis.dart';
import '../stats.dart' show sameMonth, daysIn;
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

  /// Группа — тогда показываем разбивку по подкатегориям.
  final String? groupId;

  /// Месяц, из которого открыли страницу (например, ноябрь в статистике):
  /// «этот месяц» в сводке — он. null — текущий месяц.
  final DateTime? month;

  const ItemsPage({
    super.key,
    required this.title,
    required this.test,
    this.subtitle,
    this.product = false,
    this.groupId,
    this.month,
  });

  /// Карточка одного товара по нормализованному названию.
  factory ItemsPage.product(String key, String name, {DateTime? month}) => ItemsPage(
        title: name,
        subtitle: tr('Товар'),
        product: true,
        month: month,
        test: (it) => it.key == key,
      );

  /// Все покупки группы (например, «Еда вне дома»).
  factory ItemsPage.group(Group g, {DateTime? month}) => ItemsPage(
        title: g.name,
        subtitle: tr('Группа'),
        groupId: g.id,
        month: month,
        test: (it) => catById(it.cat).groupId == g.id,
      );

  /// Все покупки подкатегории.
  factory ItemsPage.category(Cat cat, {DateTime? month}) => ItemsPage(
        title: cat.name,
        subtitle: cat.group.name,
        month: month,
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

  /// Группа/подкатегория: этот месяц против прошлого и среднего, подкатегории,
  /// что берёте чаще всего.
  List<Widget> _categoryInsights(BuildContext context, AppColors c) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final all = store.receipts;
    final thisM = month == null ? DateTime(now.year, now.month) : DateTime(month!.year, month!.month);
    final isCur = sameMonth(thisM, now);
    final prevM = DateTime(thisM.year, thisM.month - 1);
    Slice monthSlice(DateTime m) => makeSlice(all.where((r) => sameMonth(r.date, m)), itemTest: test);
    final cur = monthSlice(thisM);
    // текущий месяц ещё не кончился — сравниваем с теми же днями прошлого
    final prev = isCur
        ? makeSlice(all.where((r) => inPrevMonthUpToToday(r, prevM, today)), itemTest: test)
        : monthSlice(prevM);
    // среднее — только по месяцам, когда учёт уже вёлся
    final n6 = monthsWithData(all, thisM, 6);
    var sum6 = 0.0;
    for (var i = 1; i <= n6; i++) {
      sum6 += monthSlice(DateTime(thisM.year, thisM.month - i)).total;
    }
    // Прогноз: обычные траты растягиваем на весь месяц, а регулярные (аренда,
    // подписки) считаем как есть и добавляем те, что ещё будут в этом месяце.
    double? forecast;
    if (isCur && now.day < daysIn(now)) {
      final daily = makeSlice(all.where((r) => sameMonth(r.date, thisM) && r.source != 'recurring'), itemTest: test);
      final fixed = makeSlice(all.where((r) => sameMonth(r.date, thisM) && r.source == 'recurring'), itemTest: test);
      final ids = {for (final r in all) r.id};
      var upcoming = 0.0;
      for (final rc in store.recurring) {
        // ещё не списана в этом месяце — спишется позже
        if (rc.start.isAfter(thisM) || ids.contains(rc.receiptId(thisM))) continue;
        if (test(Item(name: rc.name, sum: rc.sum, cat: rc.cat))) upcoming += rc.sum;
      }
      forecast = daily.total / now.day * daysIn(now) + fixed.total + upcoming;
    }
    final out = <Widget>[
      ...section(
        isCur ? tr('Этот месяц') : monthTitle(thisM),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${money(cur.total)} $baseSym', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              deltaLine(c, cur.total, prev.total, isCur ? tr('Прошлый месяц к этому числу') : tr('Прошлый месяц')),
              if (n6 > 0) ...[
                const SizedBox(height: 4),
                deltaLine(
                    c,
                    cur.total,
                    sum6 / n6,
                    n6 >= 6 ? tr('В среднем за полгода') : tr('В среднем за {0} мес.', [n6])),
              ],
              if (forecast != null) ...[
                const SizedBox(height: 6),
                Text(
                  tr('Если тратить так же, к концу месяца выйдет около {0}.', ['${money(forecast)} $baseSym']),
                  style: TextStyle(fontSize: 13, color: c.muted),
                ),
              ],
            ],
          ),
        ),
      ),
    ];
    // «последние 3 месяца» — считая от конца выбранного месяца
    final end = isCur ? today : DateTime(thisM.year, thisM.month, daysIn(thisM));
    bool last90(Receipt r) => !r.date.isAfter(end) && end.difference(r.date).inDays < 90;
    if (groupId != null) {
      final last3 = makeSlice(all.where(last90), itemTest: test);
      if (last3.cats.length > 1) {
        out.addAll(section(tr('Из чего состоит'), catsBlock(context, c, last3, max: 12, month: month),
            hint: tr('Подкатегории за последние 3 месяца.'), c: c));
      }
    }
    final recent = makeSlice(all.where(last90), itemTest: test);
    if (recent.items.length > 1) {
      out.addAll(section(tr('Что берёте чаще всего'), itemsBlock(context, c, recent.itemsByCount, byCount: true, max: 6, month: month),
          hint: tr('За последние 3 месяца.'), c: c));
    }
    return out;
  }

  /// Товар: как часто покупаете, когда последний раз, как менялась цена.
  List<Widget> _productInsights(BuildContext context, AppColors c, List<Purchase> ps) {
    if (ps.isEmpty) return [];
    final now = DateTime.now();
    final asc = ps.reversed.toList(); // от старых к новым
    final days = <DateTime>{for (final p in asc) DateTime(p.receipt.date.year, p.receipt.date.month, p.receipt.date.day)}.toList()
      ..sort();
    final last = days.last;
    final sinceLast = DateTime(now.year, now.month, now.day).difference(last).inDays;
    double? every;
    if (days.length > 1) every = days.last.difference(days.first).inDays / (days.length - 1);
    var qty = 0.0;
    for (final p in ps) {
      qty += p.item.qty > 0 ? p.item.qty : 1;
    }
    final spanMonths = ((now.year - days.first.year) * 12 + now.month - days.first.month + 1).clamp(1, 1000);

    // Цена за штуку по покупкам
    final priced = asc.where((p) => p.item.sum > 0).toList();
    Purchase? minP, maxP;
    for (final p in priced) {
      if (minP == null || p.unitEur < minP.unitEur) minP = p;
      if (maxP == null || p.unitEur > maxP.unitEur) maxP = p;
    }
    final lastN = priced.length > 12 ? priced.sublist(priced.length - 12) : priced;
    final out = <Widget>[];
    out.addAll(section(
      tr('Как часто покупаете'),
      factsGrid(c, [
        (tr('последняя покупка'), sinceLast == 0 ? tr('сегодня') : tr('{0} дн. назад', [sinceLast])),
        (tr('обычно покупаете'), every == null ? '—' : tr('раз в {0} дн.', [every < 1 ? 1 : every.round()])),
        (tr('штук в месяц в среднем'), (qty / spanMonths).toStringAsFixed(1).replaceAll('.', ',')),
        (tr('в месяц в среднем'), '${money(ps.fold<double>(0, (a, p) => a + p.sumEur) / spanMonths)} $baseSym'),
      ]),
    ));
    if (every != null && sinceLast > every * 1.8 && days.length > 2) {
      out.add(const SizedBox(height: 8));
      out.add(Text(tr('Давно не покупали — обычно берёте чаще.'), style: TextStyle(fontSize: 13, color: c.muted)));
    }
    if (lastN.length > 1 && minP != null && maxP != null) {
      out.addAll(section(
        tr('Как менялась цена'),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LabeledBars(
                labels: [for (final p in lastN) dateShort(p.receipt.date)],
                bars: [for (final p in lastN) [BarPart(c.accent, p.unitEur)]],
                highlight: lastN.length - 1,
                height: 80,
              ),
              const SizedBox(height: 10),
              Text(
                tr('Дешевле всего: {0} ({1}, {2}) · дороже всего: {3} ({4}, {5})', [
                  '${money(minP.unitEur)} $baseSym',
                  minP.receipt.store,
                  dateShort(minP.receipt.date),
                  '${money(maxP.unitEur)} $baseSym',
                  maxP.receipt.store,
                  dateShort(maxP.receipt.date),
                ]),
                style: TextStyle(fontSize: 13, color: c.muted, height: 1.35),
              ),
            ],
          ),
        ),
        hint: tr('Цена за штуку в последних покупках.'),
        c: c,
      ));
    }
    return out;
  }

  /// Сравнение цены за кг/л между товарами категории: от самого дешёвого.
  List<Widget> _measureSection(BuildContext context, AppColors c, List<Purchase> ps) {
    final rows = measureRows(ps);
    if (rows.length < 2) return [];
    final shown = rows.take(15).toList();
    return [
      const SizedBox(height: 20),
      SectionTitle(tr('Цена за кг и литр')),
      const SizedBox(height: 6),
      Text(tr('Лучшая цена каждого товара и где она была. Сверху — самые дешёвые.'),
          style: TextStyle(fontSize: 13, color: c.muted)),
      const SizedBox(height: 12),
      Panel(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Column(
          children: [
            for (var i = 0; i < shown.length; i++)
              Tap(
                radius: 16,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ItemsPage.product(shown[i].key, shown[i].name))),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  decoration: BoxDecoration(
                    border: i == shown.length - 1 ? null : Border(bottom: BorderSide(color: c.line)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(shown[i].name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            Text(tr('{0} · покупок: {1}', [shown[i].bestStore, shown[i].count]),
                                style: TextStyle(fontSize: 12, color: c.muted)),
                          ],
                        ),
                      ),
                      Text(
                        '${money(shown[i].bestPrice)} $baseSym/${measureUnitLabel(shown[i].unit)}',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: i == 0 || (i > 0 && shown[i - 1].unit != shown[i].unit) ? c.good : c.text),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ];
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
    // Цену за кг/л сравниваем, только если она известна во всех магазинах.
    final byMeasure = product && stores.length > 1 && stores.every((s) => s.perMeasure != null);
    if (byMeasure) {
      stores.sort((a, b) => a.perMeasure!.compareTo(b.perMeasure!));
    } else if (product) {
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

    out.addAll(product ? _productInsights(context, c, ps) : _categoryInsights(context, c));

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
                            ? (stores[i].perMeasure != null
                                ? '${money(stores[i].perMeasure!)} $baseSym/${measureUnitLabel(stores[i].mUnit!)}'
                                : tr('≈ {0} € за шт.', [money(stores[i].avgUnit)]))
                            : '${money(stores[i].sumEur)} $baseSym',
                        style: TextStyle(
                            fontSize: 14,
                            color: stores[i].perMeasure != null && product ? c.text : c.muted,
                            fontWeight: stores[i].perMeasure != null && product
                                ? FontWeight.w600
                                : FontWeight.normal),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    product
                        ? [
                            tr('покупок: {0}, всего {1} €', [stores[i].count, money(stores[i].sumEur)]),
                            if (stores[i].perMeasure != null)
                              tr('≈ {0} € за шт.', [money(stores[i].avgUnit)]),
                          ].join(' · ')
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

    if (!product) out.addAll(_measureSection(context, c, ps));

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
                            '${shown[i].item.qty != 1 ? ' · ×${qtyStr(shown[i].item.qty)}' : ''}'
                            '${shown[i].perMeasureBase != null ? ' · ${money(shown[i].perMeasureBase!)} $baseSym/${measureUnitLabel(shown[i].item.measure!.unit)}' : ''}',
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

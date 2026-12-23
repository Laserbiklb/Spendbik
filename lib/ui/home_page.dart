import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../stats.dart';
import '../store.dart';
import '../theme.dart';
import '../notify.dart';
import 'bank_page.dart';
import 'history_page.dart';
import 'queue_page.dart';
import 'year_review_page.dart';
import 'receipt_tile.dart';
import 'period_summary_page.dart';
import 'items_page.dart';
import 'motion.dart';
import 'widgets.dart';
import '../i18n.dart';

class HomePage extends StatelessWidget {
  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenStats;
  const HomePage({super.key, required this.onOpenSettings, this.onOpenStats});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final c = AppColors.of(context);
        final month = store.month;
        final now = DateTime.now();
        final isCurrent = sameMonth(month, now);
        final st = computeMonth(store.receipts, month);
        final delta = deltaPct(store.receipts, month);
        final topCats = _topCats(st);
        final recent = store.sortedReceipts().take(5).toList();

        return SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            children: staggered([
              MonthBar(
                caption: tr('Расходы'),
                month: month,
                onPrev: () => store.shiftMonth(-1),
                onNext: store.canGoNext ? () => store.shiftMonth(1) : null,
                trailing: RoundIconButton(
                  icon: Icons.settings_outlined,
                  tooltip: tr('Настройки'),
                  onTap: onOpenSettings,
                ),
              ),
              const SizedBox(height: 16),
              if (store.needsBackupHint) ...[
                Panel(
                  color: withA(c.accent, 0.16),
                  child: Tap(
                    onTap: onOpenSettings,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Icon(Icons.shield_outlined, color: c.accent),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              tr('Давно не было резервной копии. Нажмите, чтобы сохранить данные.'),
                              style: TextStyle(fontSize: 14),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (store.autoAdded.isNotEmpty) ...[
                Panel(
                  color: withA(c.good, 0.14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.repeat, color: c.good),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          tr('Добавлено автоматически: {0}', [store.autoAdded.join(', ')]),
                          style: const TextStyle(fontSize: 14, height: 1.35),
                        ),
                      ),
                      InkWell(
                        onTap: store.clearAutoAdded,
                        child: Icon(Icons.close, size: 20, color: c.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              ..._weeklyCard(context, c, now),
              ..._queueCard(context, c),
              ..._bankCards(context, c),
              ..._wrappedBanner(context, c, now),
              Tap(
                radius: 24,
                onTap: onOpenStats,
                child: _hero(context, c, st, delta, isCurrent, month, now),
              ),
              const SizedBox(height: 20),
              SectionTitle(tr('Куда уходят деньги')),
              const SizedBox(height: 12),
              if (topCats.isEmpty)
                Panel(
                  child: Text(
                    tr('В этом месяце трат пока нет.'),
                    style: TextStyle(color: c.muted),
                  ),
                )
              else
                _catGrid(context, topCats, month),
              const SizedBox(height: 20),
              Tap(
                onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const HistoryPage())),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(child: SectionTitle(tr('Последние чеки'))),
                      Text(
                        tr('Все и поиск'),
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600, color: c.accent),
                      ),
                      Icon(Icons.chevron_right, color: c.accent, size: 20),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (recent.isEmpty)
                Panel(
                  child: Text(
                    tr('Пока нет трат. Нажмите «+» и сфотографируйте чек.'),
                    style: TextStyle(color: c.muted),
                  ),
                )
              else
                Panel(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  child: Column(
                    children: [
                      for (var i = 0; i < recent.length; i++)
                        ReceiptTile(receipt: recent[i], last: i == recent.length - 1),
                    ],
                  ),
                ),
            ]),
          ),
        );
      },
    );
  }

  List<MapEntry<String, double>> _topCats(MonthStats st) {
    final list = st.byGroup.entries.where((e) => e.value > 0).toList();
    list.sort((a, b) => b.value.compareTo(a.value));
    return list.take(4).toList();
  }

  Widget _hero(BuildContext context, AppColors c, MonthStats st, double? delta,
      bool isCurrent, DateTime month, DateTime now) {
    final days = daysIn(month);
    return Panel(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Потрачено за месяц'), style: TextStyle(fontSize: 13, color: c.muted)),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: AnimatedNumber(
                  value: st.total,
                  format: money,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 44,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1,
                    height: 1.1,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                baseSym,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: c.muted,
                ),
              ),
            ],
          ),
          if (delta != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: c.card2,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    delta.abs() < 0.5 ? '0%' : '${delta > 0 ? '+' : '−'}${delta.abs().round()}%',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: delta > 0 ? c.warn : c.good,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isCurrent
                        ? tr('к тому же периоду прошлого месяца')
                        : tr('к прошлому месяцу'),
                    style: TextStyle(fontSize: 13, color: c.muted),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          DayBars(
            values: st.daily,
            highlight: isCurrent ? now.day - 1 : -1,
            onTap: (i) => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) =>
                    PeriodSummaryPage.day(DateTime(month.year, month.month, i + 1)))),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('1', style: TextStyle(fontSize: 12, color: c.muted)),
              Text(
                isCurrent ? tr('Сегодня, {0}', [now.day]) : '$days',
                style: TextStyle(fontSize: 12, color: c.muted),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _catGrid(BuildContext context, List<MapEntry<String, double>> cats, DateTime month) {
    final c = AppColors.of(context);
    final maxV = cats.first.value;
    Widget tile(MapEntry<String, double> e) {
      final cat = groupById(e.key);
      return Tap(
        radius: 20,
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => ItemsPage.group(cat, month: month))),
        child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Dot(cat.color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    cat.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: c.muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '${money(e.value)} $baseSym',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            ShareBar(fraction: maxV > 0 ? e.value / maxV : 0, color: cat.color),
          ],
        ),
      ),
      );
    }

    final rows = <Widget>[];
    for (var i = 0; i < cats.length; i += 2) {
      rows.add(Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: tile(cats[i])),
          const SizedBox(width: 12),
          Expanded(
            child: i + 1 < cats.length ? tile(cats[i + 1]) : const SizedBox.shrink(),
          ),
        ],
      ));
      if (i + 2 < cats.length) rows.add(const SizedBox(height: 12));
    }
    return Column(children: rows);
  }

  /// Карточка «Итог недели»: в воскресенье — текущая неделя, в понедельник — прошлая.
  List<Widget> _weeklyCard(BuildContext context, AppColors c, DateTime now) {
    if (now.weekday != DateTime.sunday && now.weekday != DateTime.monday) return [];
    final monday = now.weekday == DateTime.sunday
        ? mondayOf(now)
        : addDays(mondayOf(now), -7);
    final key = dateKey(monday);
    if (store.weeklyDismissed == key) return [];
    final w = computeWeek(store.receipts, monday);
    if (w.receipts == 0) return [];
    final (title, text) = weeklyText(w);
    return [
      Tap(
        radius: 20,
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => PeriodSummaryPage.week(monday))),
        child: Panel(
        color: withA(c.accent, 0.14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.insights_outlined, color: c.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(text, style: const TextStyle(fontSize: 13, height: 1.4)),
                ],
              ),
            ),
            InkWell(
              onTap: () => store.updateSettings(() => store.weeklyDismissed = key),
              child: Icon(Icons.close, size: 20, color: c.muted),
            ),
          ],
        ),
      ),
      ),
      const SizedBox(height: 16),
    ];
  }

  /// Очередь распознавания: ждут Gemini или распознаны и ждут проверки.
  List<Widget> _queueCard(BuildContext context, AppColors c) {
    final review = store.toReview.length;
    final waiting = store.pendingScans.length;
    if (review == 0 && waiting == 0) return [];
    final lines = <String>[
      if (review > 0) tr('Распознано в фоне: {0} — проверьте', [review]),
      if (waiting > 0) tr('Ждут распознавания: {0}', [waiting]),
    ];
    return [
      Tap(
        radius: 24,
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const QueuePage())),
        child: Panel(
          color: withA(c.accent, 0.14),
          child: Row(
            children: [
              Icon(review > 0 ? Icons.fact_check_outlined : Icons.schedule, color: c.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Text(lines.join('\n'),
                    style: const TextStyle(fontSize: 14, height: 1.4)),
              ),
              Icon(Icons.chevron_right, color: c.muted),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
    ];
  }

  /// Оплаты из выписки без чека и найденная подписка.
  List<Widget> _bankCards(BuildContext context, AppColors c) {
    final out = <Widget>[];
    final n = store.pendingBank.length;
    if (n > 0) {
      out.add(Tap(
        radius: 24,
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const BankPage())),
        child: Panel(
          color: withA(c.warn, 0.14),
          child: Row(
            children: [
              Icon(Icons.account_balance_outlined, color: c.warn),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  tr('Из выписки не записано оплат: {0}. Нажмите, чтобы проверить.', [n]),
                  style: const TextStyle(fontSize: 14, height: 1.35),
                ),
              ),
              Icon(Icons.chevron_right, color: c.muted),
            ],
          ),
        ),
      ));
      out.add(const SizedBox(height: 16));
    }
    final subs = store.subscriptionHints;
    if (subs.isNotEmpty) {
      out.add(SubscriptionCard(hint: subs.first));
      out.add(const SizedBox(height: 16));
    }
    return out;
  }

  /// Баннер «Итоги года» — с 1 января, пока не посмотрели.
  List<Widget> _wrappedBanner(BuildContext context, AppColors c, DateTime now) {
    final year = now.year - 1;
    if (now.month != 1 || store.wrappedSeen >= year) return [];
    if (!yearHasData(store.receipts, year)) return [];
    return [
      Tap(
        radius: 24,
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => YearReviewPage(year: year))),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(
              colors: [Color(0xFF6D4AFF), Color(0xFFDB2777)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Row(
            children: [
              const Icon(Icons.auto_awesome, color: Colors.white, size: 30),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Итоги {0} года готовы!', [year]),
                      style: const TextStyle(
                          color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tr('Нажмите, чтобы посмотреть'),
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ],
                ),
              ),
              InkWell(
                onTap: () => store.updateSettings(() => store.wrappedSeen = year),
                child: const Icon(Icons.close, color: Colors.white, size: 20),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
    ];
  }
}

import 'package:flutter/material.dart';

import '../format.dart';
import '../i18n.dart';
import '../models.dart';
import '../stats.dart';
import '../store.dart';
import '../theme.dart';
import 'widgets.dart';

/// «Итоги года»: карточки по одной на экран, листаются вбок.
class YearReviewPage extends StatefulWidget {
  final int year;
  const YearReviewPage({super.key, required this.year});

  @override
  State<YearReviewPage> createState() => _YearReviewPageState();
}

class _Card {
  final String top;
  final String big;
  final String bottom;
  final List<Color> colors;
  final IconData icon;
  const _Card(this.top, this.big, this.bottom, this.colors, this.icon);
}

class _YearReviewPageState extends State<YearReviewPage> {
  final PageController _pc = PageController();
  int _page = 0;

  @override
  void initState() {
    super.initState();
    // «просмотрено» — только для законченного года: итоги текущего ещё
    // меняются, и 1 января карточка с полными итогами должна появиться
    if (store.wrappedSeen < widget.year && widget.year < DateTime.now().year) {
      WidgetsBinding.instance.addPostFrameCallback(
          (_) => store.updateSettings(() => store.wrappedSeen = widget.year));
    }
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  List<_Card> _cards(YearReview y) {
    const violet = [Color(0xFF6D4AFF), Color(0xFFA78BFA)];
    const pink = [Color(0xFFDB2777), Color(0xFFF472B6)];
    const orange = [Color(0xFFEA580C), Color(0xFFFBBF24)];
    const teal = [Color(0xFF0D9488), Color(0xFF34D399)];
    const blue = [Color(0xFF2563EB), Color(0xFF22D3EE)];
    const red = [Color(0xFFDC2626), Color(0xFFFB923C)];
    final out = <_Card>[
      _Card(
        tr('Ваш {0} год в Spendbik', [y.year]),
        '${money(y.total)} $baseSym',
        (y.year == DateTime.now().year
                ? tr('с 1 января по {0}', [dateStr(DateTime.now())]) + '\n'
                : '') +
            tr('потрачено за год · в среднем {0} € в месяц',
                [money(y.total / (y.activeMonths == 0 ? 1 : y.activeMonths))]),
        violet,
        Icons.auto_awesome,
      ),
    ];
    final groups = y.byGroup.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    if (groups.isNotEmpty) {
      final g = groups.first;
      final rest = groups
          .skip(1)
          .take(2)
          .map((e) => '${groupById(e.key).name} ${money(e.value)} $baseSym')
          .join(' · ');
      out.add(_Card(
        tr('Больше всего денег ушло на'),
        groupById(g.key).name,
        '${money(g.value)} $baseSym (${(g.value / y.total * 100).round()}%)${rest.isEmpty ? '' : '\n$rest'}',
        pink,
        Icons.pie_chart_outline,
      ));
    }
    if (y.topStore != null) {
      out.add(_Card(
        tr('Любимый магазин'),
        y.topStore!,
        tr('{0} посещений · {1} €', [y.topStoreVisits, money(y.topStoreSum)]),
        teal,
        Icons.storefront_outlined,
      ));
    }
    if (y.priciest != null) {
      out.add(_Card(
        tr('Самая дорогая покупка'),
        y.priciest!.name,
        '${money(y.priciestEur)} $baseSym · ${y.priciestStore ?? ''}',
        orange,
        Icons.diamond_outlined,
      ));
    }
    if (y.favItem != null && y.favItemCount > 1) {
      out.add(_Card(
        tr('Чаще всего в корзине'),
        y.favItem!,
        tr('{0} раз за год · всего {1} €', [y.favItemCount, money(y.favItemSum)]),
        blue,
        Icons.shopping_basket_outlined,
      ));
    }
    if (y.bestMonth != null) {
      out.add(_Card(
        tr('Самый дорогой месяц'),
        monthTitle(y.bestMonth!),
        '${money(y.bestMonthSum)} $baseSym',
        red,
        Icons.calendar_month_outlined,
      ));
    }
    if (y.beer > 0 || y.eatout > 0) {
      final lines = <String>[
        if (y.beer > 0) tr('Пиво: {0} €', [money(y.beer)]),
        if (y.alcohol > y.beer) tr('Весь алкоголь: {0} €', [money(y.alcohol)]),
        if (y.eatout > 0) tr('Еда вне дома: {0} €', [money(y.eatout)]),
      ];
      out.add(_Card(
        tr('Маленькие радости'),
        lines.first,
        lines.skip(1).join('\n'),
        violet,
        Icons.celebration_outlined,
      ));
    }
    if (y.daysInPeriod > 0) {
      out.add(_Card(
        tr('Дни без трат'),
        '${y.noSpendDays}',
        tr('из {0} дней с первого чека · чеков за год: {1}', [y.daysInPeriod, y.receipts]),
        teal,
        Icons.savings_outlined,
      ));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final y = computeYearReview(store.receipts, widget.year);
    final cards = _cards(y);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PageView.builder(
            controller: _pc,
            itemCount: cards.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) => _cardView(cards[i]),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
              child: Row(
                children: [
                  for (var i = 0; i < cards.length; i++)
                    Expanded(
                      child: Container(
                        height: 3,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: i <= _page ? 0.95 : 0.3),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  IconButton(
                    tooltip: tr('Назад'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cardView(_Card c) {
    return GestureDetector(
      onTapUp: (d) {
        final w = MediaQuery.of(context).size.width;
        if (d.globalPosition.dx > w / 3) {
          _pc.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        } else {
          _pc.previousPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
      },
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: c.colors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        padding: const EdgeInsets.fromLTRB(28, 90, 28, 60),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(c.icon, color: Colors.white, size: 40),
            const Spacer(),
            Text(
              c.top,
              style: const TextStyle(
                  color: Colors.white, fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            Text(
              c.big,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 44,
                  height: 1.1,
                  fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            Text(
              c.bottom,
              style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.9), fontSize: 17, height: 1.4),
            ),
            const Spacer(flex: 2),
            Text(
              'Spendbik',
              style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.7),
                  fontSize: 14,
                  fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

/// Выбор года для «Итогов»: все годы, где есть траты, с суммой и числом чеков.
Future<void> showYearPicker(BuildContext context) {
  final c = AppColors.of(context);
  final years = <int, (int, double)>{};
  for (final r in store.receipts) {
    final e = years[r.date.year] ?? (0, 0.0);
    years[r.date.year] = (e.$1 + 1, e.$2 + r.totalBase);
  }
  final list = years.keys.toList()..sort((a, b) => b.compareTo(a));
  final now = DateTime.now().year;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: c.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        children: [
          Text(tr('Итоги года'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          for (final y in list)
            Tap(
              radius: 14,
              onTap: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => YearReviewPage(year: y)));
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            y == now ? tr('{0} — с начала года', [y]) : '$y',
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            tr('Чеков и трат: {0}', [years[y]!.$1]),
                            style: TextStyle(fontSize: 12, color: c.muted),
                          ),
                        ],
                      ),
                    ),
                    Text('${money(years[y]!.$2)} $baseSym',
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600)),
                    Icon(Icons.chevron_right, color: c.muted),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

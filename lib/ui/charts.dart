import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../theme.dart';
import 'motion.dart';
import 'widgets.dart';
import '../i18n.dart';

/// Кусок столбика: цвет и значение.
class BarPart {
  final Color color;
  final double value;
  const BarPart(this.color, this.value);
}

/// Столбики с подписями снизу; каждый столбик может состоять из частей
/// (например, групп трат). По нажатию вызывает onTap с индексом.
class LabeledBars extends StatelessWidget {
  final List<String> labels;
  final List<List<BarPart>> bars;
  final int highlight;
  final ValueChanged<int>? onTap;
  final double height;

  const LabeledBars({
    super.key,
    required this.labels,
    required this.bars,
    this.highlight = -1,
    this.onTap,
    this.height = 120,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final totals = [
      for (final b in bars) b.fold<double>(0.0, (s, p) => s + math.max(0.0, p.value)),
    ];
    final maxV = totals.fold<double>(0.0, (a, b) => math.max(a, b));
    return GrowIn(
      ms: 700,
      builder: (context, grow) => Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < bars.length; i++)
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap == null ? null : () => onTap!(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: height,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: _bar(c, bars[i], totals[i], maxV, i, grow),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      labels[i],
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: i == highlight ? FontWeight.w700 : FontWeight.w400,
                        color: i == highlight ? c.text : c.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
      ),
    );
  }

  Widget _bar(AppColors c, List<BarPart> parts, double total, double maxV, int i,
      double grow) {
    if (total <= 0 || maxV <= 0) {
      return Container(
        height: 3,
        decoration: BoxDecoration(
          color: c.card2,
          borderRadius: BorderRadius.circular(3),
        ),
      );
    }
    final h = math.max(3.0, total / maxV * height * grow);
    final dim = highlight >= 0 && i != highlight;
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: SizedBox(
        height: h,
        child: Column(
          children: [
            for (final p in parts.reversed)
              if (p.value > 0)
                Expanded(
                  flex: math.max(1, (p.value / total * 1000).round()),
                  child: Container(color: dim ? withA(p.color, 0.45) : p.color),
                ),
          ],
        ),
      ),
    );
  }
}

/// Короткие названия месяцев для подписей.
const List<String> kMonthsShort = [
  'янв', 'фев', 'мар', 'апр', 'май', 'июн',
  'июл', 'авг', 'сен', 'окт', 'ноя', 'дек',
];

String monthShort(DateTime m) => tr(kMonthsShort[m.month - 1]);

/// Маленький значок изменения: «+12%» (красный) или «−8%» (зелёный).
class DeltaBadge extends StatelessWidget {
  final double? pct;
  const DeltaBadge(this.pct, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final p = pct;
    if (p == null) {
      return Text(tr('новое'), style: TextStyle(fontSize: 12, color: c.muted));
    }
    final up = p > 0;
    final txt = p.abs() < 0.5 ? '0%' : '${up ? '+' : '−'}${p.abs().round()}%';
    return Text(
      txt,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: p.abs() < 0.5 ? c.muted : (up ? kUpRed : c.good),
      ),
    );
  }
}

/// Цвет роста трат.
const Color kUpRed = Color(0xFFF05252);

/// «+5,20 €» / «−3,10 €»
String signedMoney(double v) => '${v >= 0 ? '+' : '−'}${money(v.abs())} $baseSym';

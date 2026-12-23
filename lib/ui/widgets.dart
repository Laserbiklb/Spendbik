import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../format.dart';
import '../theme.dart';
import '../i18n.dart';
import 'motion.dart';

Color withA(Color c, double o) {
  final a = (o * 255).round();
  return c.withAlpha(a < 0 ? 0 : (a > 255 ? 255 : a));
}

void toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String text,
  String? yes,
}) async {
  final c = AppColors.of(context);
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: c.card,
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(tr('Отмена')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(yes ?? tr('Удалить')),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Карточка с закруглением.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;

  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 20,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? c.card,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: child,
    );
  }
}

/// Нажимаемая область с эффектом нажатия поверх фона.
class Tap extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double radius;

  const Tap({super.key, required this.child, this.onTap, this.radius = 12});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      scale: 0.985,
      builder: (context, press) => Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: onTap,
          onHighlightChanged: onTap == null ? null : press,
          child: child,
        ),
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool secondary;

  const PrimaryButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.secondary = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final bg = secondary ? c.card2 : c.accent;
    final fg = secondary ? c.text : c.onAccent;
    return Pressable(
      builder: (context, press) => Material(
        color: onTap == null ? withA(bg, 0.5) : bg,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onHighlightChanged: onTap == null ? null : press,
          onTap: onTap == null
              ? null
              : () {
                  Haptics.tap();
                  onTap!();
                },
          // длинная надпись (немецкий, крупный шрифт) переносится на 2 строки,
          // а не вылезает за кнопку
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52, minWidth: double.infinity),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, color: fg, size: 20),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: fg,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class RoundIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  const RoundIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: c.card,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, size: 22, color: c.text),
          ),
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  const SectionTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
    );
  }
}

class Dot extends StatelessWidget {
  final Color color;
  final double size;
  const Dot(this.color, {super.key, this.size = 10});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// Заголовок с переключением месяцев.
class MonthBar extends StatelessWidget {
  final String caption;
  final DateTime month;
  final VoidCallback onPrev;
  final VoidCallback? onNext;
  final Widget? trailing;

  const MonthBar({
    super.key,
    required this.caption,
    required this.month,
    required this.onPrev,
    required this.onNext,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(caption, style: TextStyle(fontSize: 13, color: c.muted)),
              Row(
                children: [
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 44,
                    ),
                    tooltip: tr('Предыдущий месяц'),
                    onPressed: onPrev,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  // «Листопад 2026» крупным шрифтом может не влезть — уменьшаем
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        monthTitle(month),
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 44,
                    ),
                    tooltip: tr('Следующий месяц'),
                    onPressed: onNext,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Кольцевая диаграмма.
class DonutPainter extends CustomPainter {
  final List<double> values;
  final List<Color> colors;
  final Color track;
  final double stroke;

  /// 0..1 — какая часть кольца уже нарисована (для анимации).
  final double progress;

  DonutPainter(
    this.values,
    this.colors,
    this.track,
    this.stroke, [
    this.progress = 1,
  ]);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..isAntiAlias = true;
    var total = 0.0;
    for (final v in values) {
      total += v;
    }
    if (total <= 0) {
      p.color = track;
      canvas.drawArc(rect, 0, math.pi * 2, false, p);
      return;
    }
    p.color = track;
    canvas.drawArc(rect, 0, math.pi * 2, false, p);
    final gap = values.length > 1 ? 0.03 : 0.0;
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final sweep = values[i] / total * math.pi * 2 * progress;
      p.color = colors[i];
      final s = sweep - gap;
      if (s > 0) {
        canvas.drawArc(rect, start + gap / 2, s, false, p);
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant DonutPainter oldDelegate) => true;
}

/// Столбики по дням месяца.
class DayBars extends StatelessWidget {
  final List<double> values;
  final int highlight; // индекс дня или -1
  final double height;

  /// Нажатие на день (индекс от 0). Дни без трат не нажимаются.
  final ValueChanged<int>? onTap;

  const DayBars({
    super.key,
    required this.values,
    required this.highlight,
    this.height = 88,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    var maxV = 0.0;
    for (final v in values) {
      if (v > maxV) maxV = v;
    }
    return GrowIn(
      ms: 700,
      builder: (context, grow) => SizedBox(
        height: height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < values.length; i++)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  // пустой день тоже «забирает» нажатие — иначе оно уходит
                  // карточке под графиком и открывает что-то другое
                  onTap: onTap == null
                      ? null
                      : values[i] <= 0
                          ? () {}
                          : () => onTap!(i),
                  child: Container(
                    alignment: Alignment.bottomCenter,
                    height: height,
                    padding: const EdgeInsets.symmetric(horizontal: 1.5),
                    child: AnimatedContainer(
                      duration: motionDur(context, 450),
                      curve: kEase,
                      height: (values[i] > 0 && maxV > 0)
                          ? math.max(3.0, values[i] / maxV * height * grow)
                          : 3.0,
                      decoration: BoxDecoration(
                        color: values[i] > 0
                            ? withA(c.accent, i == highlight ? 1.0 : 0.5)
                            : c.card2,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Горизонтальная полоска доли.
class ShareBar extends StatelessWidget {
  final double fraction;
  final Color color;
  final double height;

  const ShareBar({
    super.key,
    required this.fraction,
    required this.color,
    this.height = 6,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final f = fraction.isNaN
        ? 0.0
        : (fraction < 0 ? 0.0 : (fraction > 1 ? 1.0 : fraction));
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: Container(
        height: height,
        color: c.card2,
        alignment: Alignment.centerLeft,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: f),
          duration: motionDur(context, 600),
          curve: kEase,
          builder: (context, w, _) => FractionallySizedBox(
            widthFactor: w,
            child: Container(height: height, color: color),
          ),
        ),
      ),
    );
  }
}

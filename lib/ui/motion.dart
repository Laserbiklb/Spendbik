import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Плавные и спокойные анимации Spendbik.
/// Если в Android включено «Убрать анимацию», всё показывается сразу.

const Curve kEase = Curves.easeOutCubic;

/// Анимации выключены в системе?
bool motionOff(BuildContext context) =>
    MediaQuery.maybeOf(context)?.disableAnimations ?? false;

/// Длительность с учётом системной настройки.
Duration motionDur(BuildContext context, int ms) =>
    motionOff(context) ? Duration.zero : Duration(milliseconds: ms);

/// Лёгкий отклик вибрацией (учитывает системную настройку «Вибрация при касании»).
class Haptics {
  static void tap() => HapticFeedback.selectionClick();
  static void success() => HapticFeedback.lightImpact();
  static void warning() => HapticFeedback.mediumImpact();
}

/// Число, которое плавно «набегает» к новому значению.
class AnimatedNumber extends StatelessWidget {
  final double value;
  final String Function(double) format;
  final TextStyle? style;
  final int maxLines;
  final TextOverflow? overflow;
  final int ms;

  const AnimatedNumber({
    super.key,
    required this.value,
    required this.format,
    this.style,
    this.maxLines = 1,
    this.overflow,
    this.ms = 700,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value),
      duration: motionDur(context, ms),
      curve: kEase,
      builder: (context, v, _) => Text(
        format(v),
        maxLines: maxLines,
        overflow: overflow,
        style: style,
      ),
    );
  }
}

/// Прогресс 0→1 при первом показе — для «рисования» графиков.
class GrowIn extends StatelessWidget {
  final Widget Function(BuildContext, double) builder;
  final int ms;
  const GrowIn({super.key, required this.builder, this.ms = 650});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motionDur(context, ms),
      curve: kEase,
      builder: (context, t, _) => builder(context, t),
    );
  }
}

/// Появление снизу с проявлением; index задаёт небольшую задержку (лесенка).
class FadeSlideIn extends StatefulWidget {
  final Widget child;
  final int index;
  const FadeSlideIn({super.key, required this.child, this.index = 0});

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 360));
  late final Animation<double> _a = CurvedAnimation(parent: _c, curve: kEase);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (motionOff(context)) {
      _c.value = 1;
      return;
    }
    final delay = math.min(widget.index, 8) * 45;
    Future.delayed(Duration(milliseconds: delay), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _a,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: _a.value,
        child: Transform.translate(
          offset: Offset(0, (1 - _a.value) * 14),
          child: child,
        ),
      ),
    );
  }
}

/// Обернуть список виджетов «лесенкой» появления.
List<Widget> staggered(List<Widget> children) => [
      for (var i = 0; i < children.length; i++)
        FadeSlideIn(index: i, child: children[i]),
    ];

/// Мягкое «нажатие»: элемент чуть уменьшается, пока на него давят.
/// builder получает функцию для InkWell.onHighlightChanged — так нажатие
/// корректно отменяется, когда пользователь начинает прокручивать список.
class Pressable extends StatefulWidget {
  final Widget Function(BuildContext, ValueChanged<bool>) builder;
  final double scale;
  const Pressable({super.key, required this.builder, this.scale = 0.97});

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down == v || !mounted) return;
    setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _down ? widget.scale : 1,
      duration: motionDur(context, _down ? 90 : 180),
      curve: kEase,
      child: widget.builder(context, _set),
    );
  }
}

/// Переход между экранами: новый экран мягко проявляется и чуть выезжает снизу.
class SoftPageTransitionsBuilder extends PageTransitionsBuilder {
  const SoftPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (motionOff(context)) return child;
    final a = CurvedAnimation(parent: animation, curve: kEase, reverseCurve: Curves.easeInCubic);
    final back = CurvedAnimation(parent: secondaryAnimation, curve: kEase);
    return FadeTransition(
      opacity: a,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(a),
        child: FadeTransition(
          opacity: Tween<double>(begin: 1, end: 0.6).animate(back),
          child: child,
        ),
      ),
    );
  }
}

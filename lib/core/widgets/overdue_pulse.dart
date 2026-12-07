import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A quiet reminder surface; the label remains fully opaque and readable.
class OverduePulse extends StatefulWidget {
  const OverduePulse({
    required this.color,
    required this.child,
    this.active = true,
    super.key,
  });

  final Color color;
  final Widget child;
  final bool active;

  @override
  State<OverduePulse> createState() => _OverduePulseState();
}

class _OverduePulseState extends State<OverduePulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  bool _reduceMotion = true;
  bool _tickerEnabled = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _updateAnimation();
  }

  @override
  void didUpdateWidget(covariant OverduePulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) _updateAnimation();
  }

  void _updateAnimation() {
    if (widget.active && !_reduceMotion && _tickerEnabled) {
      if (!_breath.isAnimating) _breath.repeat();
    } else {
      _breath.stop();
      if (!widget.active || _reduceMotion) _breath.value = 0;
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _breath,
      child: widget.child,
      builder: (context, child) {
        final amount = (1 - math.cos(_breath.value * 2 * math.pi)) / 2;
        return Material(
          color: widget.color.withValues(
            alpha: widget.active ? 0.045 + amount * 0.055 : 0,
          ),
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: child,
        );
      },
    ),
  );
}

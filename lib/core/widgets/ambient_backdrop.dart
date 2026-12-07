import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A single isolated paint layer; the page above it never rebuilds on a tick.
class AmbientBackdrop extends StatefulWidget {
  const AmbientBackdrop({required this.color, super.key});

  final Color color;

  @override
  State<AmbientBackdrop> createState() => _AmbientBackdropState();
}

class _AmbientBackdropState extends State<AmbientBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 20),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _drift.stop();
    } else if (!_drift.isAnimating) {
      _drift.repeat();
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _GlowPainter(
            phase: _drift,
            color: widget.color,
            isDark: Theme.of(context).brightness == Brightness.dark,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );
}

class _GlowPainter extends CustomPainter {
  _GlowPainter({required this.phase, required this.color, required this.isDark})
    : super(repaint: phase);

  final Animation<double> phase;
  final Color color;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = math.min(size.width * 0.66, 360.0);
    for (var i = 0; i < 3; i++) {
      final angle = phase.value * math.pi * 2 + i * math.pi * 2 / 3;
      final center = Offset(
        size.width * (0.22 + i * 0.28) + math.sin(angle) * size.width * 0.10,
        size.height * (0.16 + i * 0.31) + math.cos(angle) * 42,
      );
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: isDark ? 0.075 : 0.105),
              color.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GlowPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.isDark != isDark ||
      oldDelegate.phase != phase;
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

class PawParticles extends StatelessWidget {
  const PawParticles({this.color, super.key});

  final Color? color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: CustomPaint(
          painter: _PawParticlePainter(color ?? Theme.of(context).colorScheme.primary),
          size: Size.infinite,
        ),
      );
}

class _PawParticlePainter extends CustomPainter {
  const _PawParticlePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()..color = color.withValues(alpha: 0.28);
    final Offset center = size.center(Offset.zero);
    for (int i = 0; i < 15; i++) {
      final double angle = i * math.pi * 2 / 15;
      final double radius = 20 + (i % 5) * 8;
      final Offset point = center + Offset(math.cos(angle) * radius, math.sin(angle) * radius);
      canvas.drawCircle(point, 2.5 + (i % 3), paint);
    }
  }

  @override
  bool shouldRepaint(_PawParticlePainter oldDelegate) => oldDelegate.color != color;
}

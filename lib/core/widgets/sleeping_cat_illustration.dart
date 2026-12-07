import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/colors.dart';

/// Decorative empty-state artwork. The illustration never changes layout.
class SleepingCatIllustration extends StatefulWidget {
  const SleepingCatIllustration({this.width = 160, super.key});

  final double width;

  @override
  State<SleepingCatIllustration> createState() =>
      _SleepingCatIllustrationState();
}

class _SleepingCatIllustrationState extends State<SleepingCatIllustration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sleep = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );
  bool _reduceMotion = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (_reduceMotion || !tickerEnabled) {
      _sleep.stop();
      if (_reduceMotion) _sleep.value = 0;
    } else if (!_sleep.isAnimating) {
      _sleep.repeat();
    }
  }

  @override
  void dispose() {
    _sleep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = CreamPalette.of(Theme.of(context).brightness);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          width: widget.width,
          height: widget.width * 0.7,
          child: CustomPaint(
            painter: _SleepingCatPainter(
              animation: _sleep,
              reduceMotion: _reduceMotion,
              bodyColor: Theme.of(context).colorScheme.primary,
              inkColor: palette.textSecondary,
              groundColor: palette.surfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _SleepingCatPainter extends CustomPainter {
  _SleepingCatPainter({
    required this.animation,
    required this.reduceMotion,
    required this.bodyColor,
    required this.inkColor,
    required this.groundColor,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final bool reduceMotion;
  final Color bodyColor;
  final Color inkColor;
  final Color groundColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 200, size.height / 140);
    final body = Paint()..color = bodyColor.withValues(alpha: 0.72);
    final detail = Paint()
      ..color = inkColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.drawOval(
      const Rect.fromLTWH(23, 118, 159, 12),
      Paint()..color = groundColor,
    );

    final breath = reduceMotion
        ? 0.0
        : (1 - math.cos(animation.value * 2 * math.pi)) / 2;
    canvas.save();
    canvas.translate(100, 123);
    canvas.scale(1, 1 + breath * 0.035);
    canvas.translate(-100, -123);
    canvas.drawOval(const Rect.fromLTWH(55, 61, 125, 63), body);
    final ears = Path()
      ..moveTo(31, 71)
      ..lineTo(32, 43)
      ..quadraticBezierTo(46, 49, 53, 58)
      ..lineTo(67, 48)
      ..lineTo(81, 74)
      ..close();
    canvas.drawPath(ears, body);
    canvas.drawOval(const Rect.fromLTWH(27, 60, 62, 56), body);
    canvas.drawPath(
      Path()
        ..moveTo(34, 64)
        ..lineTo(35, 52)
        ..lineTo(44, 59)
        ..close(),
      Paint()..color = groundColor.withValues(alpha: 0.7),
    );
    canvas.drawPath(
      Path()
        ..moveTo(41, 82)
        ..quadraticBezierTo(47, 87, 54, 82)
        ..moveTo(64, 82)
        ..quadraticBezierTo(69, 87, 75, 82),
      detail,
    );
    canvas.drawOval(
      const Rect.fromLTWH(56, 90, 5, 3),
      Paint()..color = inkColor,
    );
    canvas.drawPath(
      Path()
        ..moveTo(58.5, 94)
        ..quadraticBezierTo(57, 99, 52, 97)
        ..moveTo(58.5, 94)
        ..quadraticBezierTo(60, 99, 65, 97),
      detail..strokeWidth = 1.6,
    );
    canvas.drawPath(
      Path()
        ..moveTo(38, 94)
        ..lineTo(22, 91)
        ..moveTo(38, 99)
        ..lineTo(24, 102),
      detail..color = inkColor.withValues(alpha: 0.65),
    );
    canvas.drawPath(
      Path()
        ..moveTo(166, 91)
        ..cubicTo(185, 117, 153, 133, 121, 117)
        ..quadraticBezierTo(101, 106, 94, 112),
      Paint()
        ..color = Color.lerp(bodyColor, inkColor, 0.15)!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 13
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawOval(
      const Rect.fromLTWH(48, 109, 35, 13),
      Paint()..color = Color.lerp(bodyColor, groundColor, 0.36)!,
    );
    canvas.restore();

    for (var index = 0; index < 3; index++) {
      final phase = reduceMotion
          ? 0.2 + index * 0.24
          : (animation.value + index / 3) % 1;
      final opacity = reduceMotion ? 0.45 : math.sin(phase * math.pi) * 0.65;
      final text = TextPainter(
        text: TextSpan(
          text: 'z',
          style: TextStyle(
            fontSize: 12 + phase * 6,
            fontWeight: FontWeight.w600,
            color: inkColor.withValues(alpha: opacity),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, Offset(106 + phase * 43, 47 - phase * 35));
      text.dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SleepingCatPainter oldDelegate) =>
      oldDelegate.animation != animation ||
      oldDelegate.reduceMotion != reduceMotion ||
      oldDelegate.bodyColor != bodyColor ||
      oldDelegate.inkColor != inkColor ||
      oldDelegate.groundColor != groundColor;
}

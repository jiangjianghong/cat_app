import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/motion.dart';

/// One paint layer and one finite ticker for all fifteen moving paw prints.
class PawParticles extends StatefulWidget {
  const PawParticles({
    this.color,
    this.onCompleted,
    this.sourceTickerMode,
    this.isActive,
    this.duration = const Duration(milliseconds: 420),
    super.key,
  });

  final Color? color;
  final VoidCallback? onCompleted;
  final ValueListenable<TickerModeData>? sourceTickerMode;
  final bool Function()? isActive;
  final Duration duration;

  @override
  State<PawParticles> createState() => _PawParticlesState();
}

class _PawParticlesState extends State<PawParticles>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: widget.duration)
        ..addStatusListener(_onStatus)
        ..addListener(_checkActivity);
  bool _started = false;
  bool _completed = false;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    widget.sourceTickerMode?.addListener(_checkActivity);
  }

  @override
  void didUpdateWidget(covariant PawParticles oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sourceTickerMode != widget.sourceTickerMode) {
      oldWidget.sourceTickerMode?.removeListener(_checkActivity);
      widget.sourceTickerMode?.addListener(_checkActivity);
    }
  }

  void _checkActivity() {
    if (_completed ||
        widget.sourceTickerMode?.value.enabled != false &&
            widget.isActive?.call() != false) {
      return;
    }
    _controller.stop();
    _onStatus(AnimationStatus.completed);
    _controller.value = 1;
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || _completed) return;
    _completed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onCompleted?.call();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _checkActivity();
    if (_reduceMotion) {
      _controller.stop();
      _onStatus(AnimationStatus.completed);
    } else if (!_started && !_completed) {
      _started = true;
      _controller.forward();
    }
  }

  @override
  void dispose() {
    widget.sourceTickerMode?.removeListener(_checkActivity);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: TickerMode(
          enabled: !_reduceMotion && TickerMode.valuesOf(context).enabled,
          child: CustomPaint(
            painter: _reduceMotion
                ? null
                : _PawParticlePainter(
                    widget.color ?? Theme.of(context).colorScheme.primary,
                    _controller,
                  ),
            size: Size.infinite,
          ),
        ),
      ),
    ),
  );
}

class _PawParticlePainter extends CustomPainter {
  _PawParticlePainter(this.color, this.progress) : super(repaint: progress);

  final Color color;
  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final double t = progress.value;
    if (t <= 0 || t >= 1) return;
    final double spread = AppCurves.smooth.transform(t);
    final Paint paint = Paint()
      ..color = color.withValues(alpha: (1 - t) * 0.75);
    final Offset center = size.center(Offset.zero);
    for (int i = 0; i < 15; i++) {
      final double angle = i * math.pi * 2 / 15 - math.pi / 2;
      final double radius = (32 + i % 5 * 14) * spread;
      final Offset point =
          center +
          Offset(
            math.cos(angle) * radius,
            math.sin(angle) * radius + 24 * t * t,
          );
      final double scale =
          (3.6 + i % 3 * 0.8) * math.sin(math.pi * t).clamp(0, 1);
      canvas.save();
      canvas.translate(point.dx, point.dy);
      canvas.rotate(angle + math.pi / 2 + (i.isEven ? t : -t) * 0.6);
      canvas.scale(scale);
      canvas.drawOval(const Rect.fromLTWH(-0.7, -0.1, 1.4, 1.1), paint);
      for (final Offset toe in const <Offset>[
        Offset(-0.92, -0.55),
        Offset(-0.35, -1.05),
        Offset(0.35, -1.05),
        Offset(0.92, -0.55),
      ]) {
        canvas.drawOval(
          Rect.fromCenter(center: toe, width: 0.48, height: 0.65),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_PawParticlePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.progress != progress;
}

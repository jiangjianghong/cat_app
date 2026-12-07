import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/motion.dart';
import '../../../data/db/database.dart';
import '../../../data/models/record_type.dart';

@immutable
class WeightTrendPoint {
  const WeightTrendPoint({required this.occurredAt, required this.value});

  final int occurredAt;
  final double value;

  @override
  bool operator ==(Object other) =>
      other is WeightTrendPoint &&
      other.occurredAt == occurredAt &&
      other.value == value;

  @override
  int get hashCode => Object.hash(occurredAt, value);
}

/// Never invent samples from the current value or delta. Invalid/deleted rows
/// do not create a trend; a single real sample remains a single dot.
List<WeightTrendPoint> weightTrendPoints(List<CatRecord> records) {
  final List<CatRecord> ordered =
      records
          .where(
            (CatRecord row) =>
                row.type == RecordType.weight.storageKey &&
                row.deletedAt == null &&
                row.numValue != null &&
                row.numValue!.isFinite &&
                row.numValue! > 0,
          )
          .toList()
        ..sort((CatRecord a, CatRecord b) {
          final int occurred = a.occurredAt.compareTo(b.occurredAt);
          if (occurred != 0) return occurred;
          final int created = a.createdAt.compareTo(b.createdAt);
          if (created != 0) return created;
          return b.id.compareTo(a.id);
        });
  return List<WeightTrendPoint>.unmodifiable(<WeightTrendPoint>[
    for (final CatRecord row in ordered)
      WeightTrendPoint(occurredAt: row.occurredAt, value: row.numValue!),
  ]);
}

/// A chronological line, revealed along its actual path length. Only the
/// painter listens to the two controllers; a pulse never rebuilds the tile.
class WeightSparkline extends StatefulWidget {
  const WeightSparkline({
    required this.points,
    required this.color,
    this.height = 24,
    super.key,
  });

  final List<WeightTrendPoint> points;
  final Color color;
  final double height;

  @override
  State<WeightSparkline> createState() => _WeightSparklineState();
}

class _WeightSparklineState extends State<WeightSparkline>
    with TickerProviderStateMixin {
  late final AnimationController _draw = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..addStatusListener(_onDrawStatus);
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: AppDurations.breath,
  );
  late final Listenable _paint = Listenable.merge(<Listenable>[_draw, _pulse]);
  bool _active = false;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (!_initialized) {
      _initialized = true;
      _restart();
    } else if (!_active) {
      _draw.value = 1;
      _pulse.stop();
      _pulse.value = 0;
    } else {
      _updatePulse();
    }
  }

  @override
  void didUpdateWidget(covariant WeightSparkline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(widget.points, oldWidget.points)) _restart();
  }

  void _restart() {
    _pulse.stop();
    _pulse.value = 0;
    if (_active && widget.points.length > 1) {
      _draw.forward(from: 0);
    } else {
      _draw.value = 1;
      _updatePulse();
    }
  }

  void _onDrawStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _updatePulse();
  }

  void _updatePulse() {
    if (_active && widget.points.isNotEmpty && _draw.isCompleted) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _draw.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.points.isEmpty) return const SizedBox.shrink();
    return Semantics(
      label: widget.points.length == 1
          ? '体重记录 1 次，暂无趋势'
          : '最近 ${widget.points.length} 次体重，'
                '${widget.points.first.value.toStringAsFixed(1)} 至 '
                '${widget.points.last.value.toStringAsFixed(1)} 千克',
      image: true,
      child: RepaintBoundary(
        child: SizedBox(
          width: double.infinity,
          height: widget.height,
          child: CustomPaint(
            key: const ValueKey<String>('weight-sparkline-paint'),
            painter: _WeightSparklinePainter(
              points: widget.points,
              color: widget.color,
              draw: _draw,
              pulse: _pulse,
              repaint: _paint,
            ),
          ),
        ),
      ),
    );
  }
}

class _WeightSparklinePainter extends CustomPainter {
  _WeightSparklinePainter({
    required this.points,
    required this.color,
    required this.draw,
    required this.pulse,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final List<WeightTrendPoint> points;
  final Color color;
  final Animation<double> draw;
  final Animation<double> pulse;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width <= 12 || size.height <= 12) return;
    const double inset = 6;
    final double low = points
        .map((WeightTrendPoint p) => p.value)
        .reduce(math.min);
    final double high = points
        .map((WeightTrendPoint p) => p.value)
        .reduce(math.max);
    final int firstTime = points.first.occurredAt;
    final int timeSpan = points.last.occurredAt - firstTime;
    final List<Offset> positions = <Offset>[
      for (final (int index, WeightTrendPoint point) in points.indexed)
        Offset(
          points.length == 1
              ? size.width - inset
              : inset +
                    (size.width - 2 * inset) *
                        (timeSpan == 0
                            ? index / (points.length - 1)
                            : (point.occurredAt - firstTime) / timeSpan),
          high == low
              ? size.height / 2
              : inset +
                    (size.height - 2 * inset) *
                        (high - point.value) /
                        (high - low),
        ),
    ];
    final Path path = Path()..moveTo(positions.first.dx, positions.first.dy);
    if (positions.length == 2) {
      path.lineTo(positions[1].dx, positions[1].dy);
    } else if (positions.length > 2) {
      for (int i = 1; i < positions.length - 1; i++) {
        final Offset mid = Offset(
          (positions[i].dx + positions[i + 1].dx) / 2,
          (positions[i].dy + positions[i + 1].dy) / 2,
        );
        path.quadraticBezierTo(
          positions[i].dx,
          positions[i].dy,
          mid.dx,
          mid.dy,
        );
      }
      path.lineTo(positions.last.dx, positions.last.dy);
    }
    final double reveal = AppCurves.smooth.transform(draw.value.clamp(0, 1));
    final Paint line = Paint()
      ..color = color
      ..strokeWidth = size.width > 120 ? 2.3 : 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (positions.length > 1) {
      for (final metric in path.computeMetrics()) {
        final double length = metric.length * reveal;
        final Path revealed = metric.extractPath(0, length);
        if (size.height >= 28 && length > 1) {
          final Offset? tip = metric.getTangentForOffset(length)?.position;
          final double endX = tip?.dx ?? positions.last.dx;
          final Path fill = Path.from(revealed)
            ..lineTo(endX, size.height)
            ..lineTo(positions.first.dx, size.height)
            ..close();
          canvas.drawPath(
            fill,
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  color.withValues(alpha: 0.16),
                  color.withValues(alpha: 0.0),
                ],
              ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
          );
        }
        canvas.drawPath(revealed, line);
      }
    }
    if (reveal < 1) return;
    final Offset endpoint = positions.last;
    final double phase = AppCurves.gentle.transform(pulse.value);
    canvas.drawCircle(
      endpoint,
      3 + phase * 3,
      Paint()..color = color.withValues(alpha: 0.22 * (1 - phase)),
    );
    canvas.drawCircle(endpoint, 2.6, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_WeightSparklinePainter oldDelegate) =>
      !listEquals(oldDelegate.points, points) || oldDelegate.color != color;
}

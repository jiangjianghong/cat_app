import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../data/models/record_statistics.dart';

/// Control points stay within each segment's endpoint range. Equal timestamps
/// become vertical segments and never enter slope division.
class TrendSegment {
  const TrendSegment(this.start, this.control1, this.control2, this.end);
  final Offset start;
  final Offset control1;
  final Offset control2;
  final Offset end;

  Offset at(double t) {
    final s = 1 - t;
    return start * (s * s * s) +
        control1 * (3 * s * s * t) +
        control2 * (3 * s * t * t) +
        end * (t * t * t);
  }
}

List<TrendSegment> buildTrendSegments(List<Offset> points) {
  if (points.length < 2) return const [];
  final slopes = <double>[];
  for (var i = 0; i < points.length - 1; i++) {
    final dx = points[i + 1].dx - points[i].dx;
    slopes.add(dx == 0 ? 0 : (points[i + 1].dy - points[i].dy) / dx);
  }
  final tangents = List<double>.filled(points.length, 0);
  tangents[0] = slopes.first;
  tangents[tangents.length - 1] = slopes.last;
  for (var i = 1; i < points.length - 1; i++) {
    final a = slopes[i - 1];
    final b = slopes[i];
    tangents[i] = a * b <= 0 ? 0 : 2 * a * b / (a + b);
  }
  return List.generate(slopes.length, (i) {
    final p = points[i];
    final q = points[i + 1];
    final dx = (q.dx - p.dx) / 3;
    final low = math.min(p.dy, q.dy);
    final high = math.max(p.dy, q.dy);
    return TrendSegment(
      p,
      Offset(p.dx + dx, (p.dy + tangents[i] * dx).clamp(low, high)),
      Offset(q.dx - dx, (q.dy - tangents[i + 1] * dx).clamp(low, high)),
      q,
    );
  }, growable: false);
}

class WeightChart extends StatefulWidget {
  const WeightChart({
    required this.statistics,
    required this.accent,
    required this.onAddRecord,
    this.label = '体重',
    this.unit = 'kg',
    super.key,
  });
  final NumericStatistics statistics;
  final Color accent;
  final VoidCallback onAddRecord;
  final String label;
  final String unit;

  @override
  State<WeightChart> createState() => _WeightChartState();
}

class _WeightChartState extends State<WeightChart> {
  String? _selectedId;

  int _selectedIndex(List<NumericPoint> points) {
    final index = points.indexWhere((point) => point.recordId == _selectedId);
    return index < 0 ? points.length - 1 : index;
  }

  void _moveSelection(int delta) {
    final points = widget.statistics.points;
    if (points.isEmpty) return;
    final index = _selectedIndex(points) + delta;
    if (index < 0 || index >= points.length) return;
    setState(() => _selectedId = points[index].recordId);
  }

  String _pointDescription(NumericPoint point) =>
      '${DateFormat('yyyy 年 M 月 d 日 HH:mm').format(point.occurredAt.toLocal())}  ·  ${point.value.toStringAsFixed(1)} ${widget.unit}';

  String _pointSemantics(int index) =>
      '第 ${index + 1} 条，共 ${widget.statistics.points.length} 条，${_pointDescription(widget.statistics.points[index])}';

  void _select(Offset location, Size size) {
    final points = widget.statistics.points;
    if (points.isEmpty) return;
    final geometry = _ChartGeometry(points, size);
    NumericPoint nearest = points.first;
    double distance = double.infinity;
    for (final point in points) {
      final pos = geometry.position(point);
      // Y breaks ties for multiple records with the same timestamp.
      final d =
          (pos.dx - location.dx).abs() * 10000 + (pos.dy - location.dy).abs();
      if (d < distance) {
        distance = d;
        nearest = point;
      }
    }
    setState(() => _selectedId = nearest.recordId);
  }

  @override
  Widget build(BuildContext context) {
    final stats = widget.statistics;
    final text = Theme.of(context).textTheme;
    if (stats.points.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Column(
            children: [
              Text('还没有${widget.label}记录', style: text.bodyMedium),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: widget.onAddRecord,
                icon: const Icon(Icons.add),
                label: Text('记录第一次${widget.label}'),
              ),
            ],
          ),
        ),
      );
    }
    final selectedIndex = _selectedIndex(stats.points);
    final selected = stats.points[selectedIndex];
    final hasPrevious = selectedIndex > 0;
    final hasNext = selectedIndex < stats.points.length - 1;
    final delta = stats.previousDelta;
    final summary =
        '${stats.points.length} 条${widget.label}记录，最新 ${stats.latest?.toStringAsFixed(1)} ${widget.unit}'
        '，最低 ${stats.minimum?.toStringAsFixed(1)}，最高 ${stats.maximum?.toStringAsFixed(1)}'
        '${delta == null ? '' : '，较前次 ${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1)} ${widget.unit}'}';
    return Semantics(
      label: summary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 16,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${stats.latest!.toStringAsFixed(1)} ${widget.unit}',
                style: text.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontFeatures: [const ui.FontFeature.tabularFigures()],
                ),
              ),
              if (delta != null)
                Text(
                  '较前次 ${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1)} ${widget.unit}',
                  style: text.bodySmall,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '范围内最低 ${stats.minimum!.toStringAsFixed(1)} · 最高 ${stats.maximum!.toStringAsFixed(1)} ${widget.unit}',
            style: text.bodySmall,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              if (stats.points.length > 1)
                IconButton(
                  tooltip: '上一条${widget.label}记录',
                  onPressed: hasPrevious ? () => _moveSelection(-1) : null,
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  icon: const Icon(Icons.chevron_left),
                ),
              Expanded(
                // One adjustable node exposes the full raw history without
                // building a semantics node for every painted data point.
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  slider: stats.points.length > 1,
                  label: '${widget.label}历史数据点',
                  value: _pointSemantics(selectedIndex),
                  increasedValue: hasNext
                      ? _pointSemantics(selectedIndex + 1)
                      : null,
                  decreasedValue: hasPrevious
                      ? _pointSemantics(selectedIndex - 1)
                      : null,
                  onIncrease: hasNext ? () => _moveSelection(1) : null,
                  onDecrease: hasPrevious ? () => _moveSelection(-1) : null,
                  excludeSemantics: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: widget.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _pointDescription(selected),
                          style: text.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.onSurface,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (stats.points.length > 1)
                IconButton(
                  tooltip: '下一条${widget.label}记录',
                  onPressed: hasNext ? () => _moveSelection(1) : null,
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  icon: const Icon(Icons.chevron_right),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (stats.points.length == 1)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Row(
                children: [
                  Icon(Icons.circle, size: 10, color: widget.accent),
                  const SizedBox(width: 10),
                  const Expanded(child: Text('记下下一次，慢慢看见变化')),
                ],
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, 180);
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (event) => _select(event.localPosition, size),
                  onHorizontalDragUpdate: (event) =>
                      _select(event.localPosition, size),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 400),
                    builder: (_, progress, _) => CustomPaint(
                      size: size,
                      painter: _TrendPainter(
                        stats: stats,
                        accent: widget.accent,
                        selectedId: selected.recordId,
                        progress: progress,
                        gridColor: Theme.of(context).dividerColor,
                      ),
                    ),
                  ),
                );
              },
            ),
          if (stats.points.length > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  DateFormat(
                    'M/d',
                  ).format(stats.points.first.occurredAt.toLocal()),
                  style: text.bodySmall,
                ),
                Text(
                  DateFormat(
                    'M/d',
                  ).format(stats.points.last.occurredAt.toLocal()),
                  style: text.bodySmall,
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ChartGeometry {
  _ChartGeometry(this.points, this.size);
  final List<NumericPoint> points;
  final Size size;
  late final double minY = points.map((p) => p.value).reduce(math.min);
  late final double maxY = points.map((p) => p.value).reduce(math.max);
  Offset position(NumericPoint point) {
    final first = points.first.occurredAt.millisecondsSinceEpoch;
    final span = points.last.occurredAt.millisecondsSinceEpoch - first;
    final x = span == 0
        ? .5
        : (point.occurredAt.millisecondsSinceEpoch - first) / span;
    final y = maxY == minY ? .5 : (point.value - minY) / (maxY - minY);
    return Offset(
      10 + x * math.max(0, size.width - 20),
      18 + (1 - y) * (size.height - 36),
    );
  }
}

class _TrendPainter extends CustomPainter {
  const _TrendPainter({
    required this.stats,
    required this.accent,
    required this.selectedId,
    required this.progress,
    required this.gridColor,
  });
  final NumericStatistics stats;
  final Color accent;
  final String selectedId;
  final double progress;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (stats.points.length < 2) return;
    final geometry = _ChartGeometry(stats.points, size);
    final points = downsampleTrend(
      stats.points,
      pixelWidth: math.max(1, size.width.floor()),
    );
    final offsets = points.map(geometry.position).toList();
    final path = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (final segment in buildTrendSegments(offsets)) {
      path.cubicTo(
        segment.control1.dx,
        segment.control1.dy,
        segment.control2.dx,
        segment.control2.dy,
        segment.end.dx,
        segment.end.dy,
      );
    }
    for (final y in [18.0, size.height / 2, size.height - 18]) {
      canvas.drawLine(
        Offset(10, y),
        Offset(size.width - 10, y),
        Paint()
          ..color = gridColor
          ..strokeWidth = .7,
      );
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width * progress, size.height));
    final fill = Path.from(path)
      ..lineTo(offsets.last.dx, size.height - 8)
      ..lineTo(offsets.first.dx, size.height - 8)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height), [
          accent.withValues(alpha: .22),
          accent.withValues(alpha: .01),
        ]),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
    if (points.length < 70) {
      for (final point in offsets) {
        canvas.drawCircle(point, 2.5, Paint()..color = accent);
      }
    }
    final selected = stats.points
        .where((p) => p.recordId == selectedId)
        .firstOrNull;
    if (selected != null) {
      final pos = geometry.position(selected);
      canvas.drawLine(
        Offset(pos.dx, 10),
        Offset(pos.dx, size.height - 10),
        Paint()..color = accent.withValues(alpha: .25),
      );
      canvas.drawCircle(pos, 6, Paint()..color = accent.withValues(alpha: .2));
      canvas.drawCircle(pos, 3.5, Paint()..color = accent);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      old.stats != stats ||
      old.accent != accent ||
      old.selectedId != selectedId ||
      old.progress != progress ||
      old.gridColor != gridColor;
}

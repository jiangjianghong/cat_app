import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/motion.dart';

/// RefreshIndicator keeps ownership of scroll/arming semantics and cancellation.
class CatRefreshIndicator extends StatefulWidget {
  const CatRefreshIndicator({
    required this.onRefresh,
    required this.child,
    this.enabled = true,
    super.key,
  });

  final RefreshCallback onRefresh;
  final Widget child;
  final bool enabled;

  @override
  State<CatRefreshIndicator> createState() => _CatRefreshIndicatorState();
}

class _CatRefreshIndicatorState extends State<CatRefreshIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _stretch = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );
  RefreshIndicatorStatus? _status;
  double _pull = 0;
  bool _reduceMotion = true;

  bool get _refreshing => _status == RefreshIndicatorStatus.refresh;
  bool get _visible =>
      _status != null &&
      _status != RefreshIndicatorStatus.canceled &&
      _status != RefreshIndicatorStatus.done;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _syncAnimation();
  }

  void _syncAnimation() {
    if (_refreshing && !_reduceMotion && TickerMode.valuesOf(context).enabled) {
      if (!_stretch.isAnimating) _stretch.repeat(reverse: true);
    } else {
      _stretch.stop();
    }
  }

  void _changed(RefreshIndicatorStatus? value) {
    if (!mounted) return;
    final bool enteringDrag =
        value == RefreshIndicatorStatus.drag &&
        _status != RefreshIndicatorStatus.drag &&
        _status != RefreshIndicatorStatus.armed;
    setState(() {
      _status = value;
      if (value == null ||
          value == RefreshIndicatorStatus.done ||
          value == RefreshIndicatorStatus.canceled ||
          enteringDrag) {
        _pull = 0;
      }
    });
    _syncAnimation();
  }

  bool _scroll(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (_status == RefreshIndicatorStatus.drag ||
        _status == RefreshIndicatorStatus.armed) {
      double delta = 0;
      if (notification is OverscrollNotification) {
        delta = -notification.overscroll;
      } else if (notification is ScrollUpdateNotification) {
        delta = -(notification.scrollDelta ?? 0);
      }
      if (delta != 0) {
        setState(() => _pull = (_pull + delta / 140).clamp(0.0, 1.0));
      }
    }
    return false;
  }

  @override
  void dispose() {
    _stretch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = CreamPalette.of(Theme.of(context).brightness);
    return Stack(
      children: [
        RefreshIndicator.noSpinner(
          onRefresh: () {
            // Flutter 3.44 does not report the refresh state through
            // onStatusChange, so start our artwork at the actual callback.
            _changed(RefreshIndicatorStatus.refresh);
            return widget.onRefresh();
          },
          onStatusChange: _changed,
          notificationPredicate: (notification) =>
              widget.enabled && notification.depth == 0,
          semanticsLabel: '刷新猫咪记录',
          child: NotificationListener<ScrollNotification>(
            onNotification: _scroll,
            child: widget.child,
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _visible ? 1 : 0,
              duration: _reduceMotion ? Duration.zero : AppDurations.normal,
              child: Semantics(
                liveRegion: _visible,
                label: !_visible
                    ? null
                    : _refreshing
                    ? '正在刷新'
                    : _status == RefreshIndicatorStatus.armed
                    ? '松开刷新'
                    : '下拉刷新',
                excludeSemantics: true,
                child: Center(
                  child: RepaintBoundary(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(28),
                        boxShadow: [
                          BoxShadow(
                            color: palette.shadowNear,
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: SizedBox(
                        width: 108,
                        height: 60,
                        child: CustomPaint(
                          key: const ValueKey('stretching-cat'),
                          painter: _StretchingCatPainter(
                            motion: _stretch,
                            pull: _pull,
                            refreshing: _refreshing && !_reduceMotion,
                            reduceMotion: _reduceMotion,
                            color: Theme.of(context).colorScheme.primary,
                            ink: palette.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StretchingCatPainter extends CustomPainter {
  _StretchingCatPainter({
    required this.motion,
    required this.pull,
    required this.refreshing,
    required this.reduceMotion,
    required this.color,
    required this.ink,
  }) : super(repaint: motion);

  final Animation<double> motion;
  final double pull;
  final bool refreshing;
  final bool reduceMotion;
  final Color color;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final stretch = reduceMotion
        ? 0.55
        : refreshing
        ? AppCurves.gentle.transform(motion.value)
        : pull;
    canvas.save();
    canvas.translate(8, 5);
    canvas.scale(size.width / 108, size.height / 60);
    final body = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(18 - stretch * 5, 43)
        ..lineTo(37, 33 + stretch * 4)
        ..quadraticBezierTo(52, 4 - stretch * 4, 68, 24 - stretch * 5)
        ..lineTo(78 + stretch * 4, 43),
      body,
    );
    canvas.drawPath(
      Path()
        ..moveTo(67, 25 - stretch * 5)
        ..quadraticBezierTo(88, 12, 83 + stretch * 4, 5),
      body..strokeWidth = 6,
    );
    canvas.save();
    canvas.translate(25 - stretch * 6, 29 + stretch * 6);
    canvas.rotate(-stretch * math.pi / 14);
    canvas.drawPath(
      Path()
        ..moveTo(-13, -1)
        ..lineTo(-13, -13)
        ..lineTo(-3, -7)
        ..lineTo(7, -12)
        ..lineTo(11, 0)
        ..close(),
      Paint()..color = color,
    );
    canvas.drawOval(
      const Rect.fromLTWH(-14, -5, 27, 21),
      Paint()..color = color,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-8, 4)
        ..quadraticBezierTo(-5, 7, -2, 4)
        ..moveTo(3, 4)
        ..quadraticBezierTo(6, 7, 9, 4),
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _StretchingCatPainter oldDelegate) =>
      oldDelegate.pull != pull ||
      oldDelegate.refreshing != refreshing ||
      oldDelegate.reduceMotion != reduceMotion ||
      oldDelegate.color != color ||
      oldDelegate.ink != ink ||
      oldDelegate.motion != motion;
}

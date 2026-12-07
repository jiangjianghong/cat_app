import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../theme/motion.dart';

/// A presentation owner can shorten and observe actual rolls in its subtree.
class RollingTextScope extends InheritedWidget {
  const RollingTextScope({
    required this.duration,
    required super.child,
    this.onRoll,
    this.onRollDisposed,
    super.key,
  });

  final Duration duration;
  final ValueChanged<Animation<double>>? onRoll;
  final ValueChanged<Animation<double>>? onRollDisposed;

  static RollingTextScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RollingTextScope>();

  @override
  bool updateShouldNotify(RollingTextScope oldWidget) =>
      duration != oldWidget.duration ||
      onRoll != oldWidget.onRoll ||
      onRollDisposed != oldWidget.onRollDisposed;
}

/// Rolls only numeric glyphs. Integer places align from the decimal point, so
/// 9.9 → 10.0 does not accidentally treat the old tenths as the new ones digit.
/// Assistive technology sees just the complete final label, never wheel frames.
class RollingText extends StatefulWidget {
  const RollingText({
    required this.text,
    required this.style,
    this.duration,
    super.key,
  });

  final String text;
  final TextStyle style;
  final Duration? duration;

  @override
  State<RollingText> createState() => _RollingTextState();
}

class _RollingTextState extends State<RollingText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _roll = AnimationController(
    vsync: this,
    duration: widget.duration ?? AppDurations.transition,
    value: 1,
  );
  late String _previous = widget.text;
  bool _enabled = false;
  ValueChanged<Animation<double>>? _onRollDisposed;
  Duration get _duration =>
      widget.duration ??
      RollingTextScope.maybeOf(context)?.duration ??
      AppDurations.transition;
  _TextFrame? _fromFrame;
  _TextFrame? _toFrame;
  TextStyle? _frameStyle;
  TextDirection? _frameDirection;
  TextScaler? _frameScaler;
  String? _frameFrom;
  String? _frameTo;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    _roll.duration = _duration;
    if (!_enabled) {
      _previous = widget.text;
      _roll.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant RollingText oldWidget) {
    super.didUpdateWidget(oldWidget);
    _roll.duration = _duration;
    if (widget.text == oldWidget.text) return;
    // A fast second stream update always supersedes the previous destination.
    // Choose the nearer complete frame rather than replaying a stale target.
    _previous = _roll.value < 0.5 ? _previous : oldWidget.text;
    if (_enabled && _duration > Duration.zero) {
      _roll.forward(from: 0);
      final scope = RollingTextScope.maybeOf(context);
      _onRollDisposed = scope?.onRollDisposed;
      scope?.onRoll?.call(_roll);
    } else {
      _previous = widget.text;
      _roll.value = 1;
    }
  }

  @override
  void dispose() {
    _onRollDisposed?.call(_roll);
    _roll.dispose();
    _fromFrame?.dispose();
    _toFrame?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle style = DefaultTextStyle.of(
      context,
    ).style.merge(widget.style);
    final TextDirection direction = Directionality.of(context);
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    if (_frameFrom != _previous ||
        _frameTo != widget.text ||
        _frameStyle != style ||
        _frameDirection != direction ||
        _frameScaler != scaler) {
      _fromFrame?.dispose();
      _toFrame?.dispose();
      _fromFrame = _TextFrame(_previous, style, direction, scaler);
      _toFrame = _TextFrame(widget.text, style, direction, scaler);
      _frameFrom = _previous;
      _frameTo = widget.text;
      _frameStyle = style;
      _frameDirection = direction;
      _frameScaler = scaler;
    }
    final _TextFrame from = _fromFrame!;
    final _TextFrame to = _toFrame!;
    return Semantics(
      label: widget.text,
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _roll,
          builder: (BuildContext context, Widget? child) {
            if (_roll.isCompleted || _previous == widget.text) return child!;
            final double t = AppCurves.smooth.transform(_roll.value);
            return SizedBox(
              width: lerpDouble(from.layout.width, to.layout.width, t),
              height: from.layout.height > to.layout.height
                  ? from.layout.height
                  : to.layout.height,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: <Widget>[
                  // Retain a real final Text for natural baseline/selection
                  // layout; it never contributes an intermediate semantic node.
                  Opacity(opacity: 0, child: child),
                  Positioned.fill(
                    child: CustomPaint(
                      key: const ValueKey<String>('rolling-text-paint'),
                      painter: _RollingTextPainter(
                        from: from,
                        to: to,
                        progress: t,
                        style: style,
                        direction: direction,
                        scaler: scaler,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
          child: Text(widget.text, style: style, maxLines: 1, softWrap: false),
        ),
      ),
    );
  }
}

class _Digit {
  const _Digit({required this.glyph, required this.x, required this.width});

  final String glyph;
  final double x;
  final double width;
}

class _TextFrame {
  _TextFrame(
    String text,
    TextStyle style,
    TextDirection direction,
    TextScaler scaler,
  ) : layout = _layout(TextSpan(text: text, style: style), direction, scaler),
      decoration = _layout(_withoutDigits(text, style), direction, scaler) {
    int group = 0;
    for (final RegExpMatch match in _number.allMatches(text)) {
      final String number = match.group(0)!;
      numbers[group] = double.tryParse(number) ?? 0;
      final int decimal = number.indexOf('.');
      final int integerEnd = decimal < 0 ? number.length : decimal;
      for (int i = 0; i < number.length; i++) {
        final String glyph = number[i];
        if (!_digit.hasMatch(glyph)) continue;
        final int place = i < integerEnd ? integerEnd - i - 1 : integerEnd - i;
        final List<TextBox> boxes = layout.getBoxesForSelection(
          TextSelection(
            baseOffset: match.start + i,
            extentOffset: match.start + i + 1,
          ),
        );
        if (boxes.isEmpty) continue;
        final TextBox box = boxes.first;
        digits[(group, place)] = _Digit(
          glyph: glyph,
          x: box.left,
          width: box.right - box.left,
        );
      }
      group++;
    }
  }

  static final RegExp _number = RegExp(r'[-+]?[0-9]+(?:[.][0-9]+)?');
  static final RegExp _digit = RegExp(r'[0-9]');
  final TextPainter layout;
  final TextPainter decoration;
  final Map<(int, int), _Digit> digits = <(int, int), _Digit>{};
  final Map<int, double> numbers = <int, double>{};

  void dispose() {
    layout.dispose();
    decoration.dispose();
  }

  static TextPainter _layout(
    TextSpan span,
    TextDirection direction,
    TextScaler scaler,
  ) => TextPainter(
    text: span,
    textDirection: direction,
    textScaler: scaler,
    maxLines: 1,
  )..layout();

  static TextSpan _withoutDigits(String text, TextStyle style) {
    final List<InlineSpan> spans = <InlineSpan>[];
    int start = 0;
    for (final RegExpMatch match in _digit.allMatches(text)) {
      if (match.start > start) {
        spans.add(TextSpan(text: text.substring(start, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(0),
          style: const TextStyle(color: Colors.transparent),
        ),
      );
      start = match.end;
    }
    if (start < text.length) spans.add(TextSpan(text: text.substring(start)));
    return TextSpan(style: style, children: spans);
  }
}

class _RollingTextPainter extends CustomPainter {
  const _RollingTextPainter({
    required this.from,
    required this.to,
    required this.progress,
    required this.style,
    required this.direction,
    required this.scaler,
  });

  final _TextFrame from;
  final _TextFrame to;
  final double progress;
  final TextStyle style;
  final TextDirection direction;
  final TextScaler scaler;

  void _paintDecoration(Canvas canvas, TextPainter text, double opacity) {
    if (opacity <= 0) return;
    canvas.saveLayer(
      Offset.zero & text.size,
      Paint()..color = Colors.white.withValues(alpha: opacity),
    );
    text.paint(canvas, Offset.zero);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    _paintDecoration(canvas, from.decoration, 1 - progress);
    _paintDecoration(canvas, to.decoration, progress);
    final Set<(int, int)> places = <(int, int)>{
      ...from.digits.keys,
      ...to.digits.keys,
    };
    for (final (int group, int place) in places) {
      final _Digit? a = from.digits[(group, place)];
      final _Digit? b = to.digits[(group, place)];
      final double x = lerpDouble(a?.x ?? b!.x, b?.x ?? a!.x, progress)!;
      final double width = lerpDouble(
        a?.width ?? b!.width,
        b?.width ?? a!.width,
        progress,
      )!;
      final double sign = (to.numbers[group] ?? 0) >= (from.numbers[group] ?? 0)
          ? 1
          : -1;
      if (a?.glyph == b?.glyph) {
        _paintDigit(canvas, a!.glyph, x, 0, width);
      } else {
        if (a != null) {
          _paintDigit(
            canvas,
            a.glyph,
            x,
            -sign * size.height * progress,
            width,
          );
        }
        if (b != null) {
          _paintDigit(
            canvas,
            b.glyph,
            x,
            sign * size.height * (1 - progress),
            width,
          );
        }
      }
    }
    canvas.restore();
  }

  void _paintDigit(
    Canvas canvas,
    String glyph,
    double x,
    double y,
    double width,
  ) {
    final TextPainter digit = _TextFrame._layout(
      TextSpan(text: glyph, style: style),
      direction,
      scaler,
    );
    final double baseline = lerpDouble(
      from.layout.computeDistanceToActualBaseline(TextBaseline.alphabetic),
      to.layout.computeDistanceToActualBaseline(TextBaseline.alphabetic),
      progress,
    )!;
    digit.paint(
      canvas,
      Offset(
        x + (width - digit.width) / 2,
        y +
            baseline -
            digit.computeDistanceToActualBaseline(TextBaseline.alphabetic),
      ),
    );
    digit.dispose();
  }

  @override
  bool shouldRepaint(_RollingTextPainter oldDelegate) => true;
}

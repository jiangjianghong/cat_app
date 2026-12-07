import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';

import '../../core/theme/motion.dart';

/// Samples the shared physical spring, including its small settling overshoot.
class RecordSpringCurve extends Curve {
  const RecordSpringCurve();

  @override
  double transformInternal(double t) =>
      SpringSimulation(AppCurves.spring, 0, 1, 0).x(t * 0.65);
}

/// Animate measured content height, rather than a container with no height.
class RecordElasticSize extends StatefulWidget {
  const RecordElasticSize({required this.child, super.key});

  final Widget child;

  @override
  State<RecordElasticSize> createState() => _RecordElasticSizeState();
}

class _RecordElasticSizeState extends State<RecordElasticSize> {
  final GlobalKey _contentKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final Widget contents = KeyedSubtree(key: _contentKey, child: widget.child);
    // A zero-duration AnimatedSize can synchronously notify its own layout
    // listener during performLayout. Bypass it entirely, preserving field state
    // through the GlobalKey when accessibility settings change during editing.
    if (MediaQuery.disableAnimationsOf(context)) return contents;
    return AnimatedSize(
      duration: const Duration(milliseconds: 650),
      curve: const RecordSpringCurve(),
      alignment: Alignment.topCenter,
      clipBehavior: Clip.hardEdge,
      child: contents,
    );
  }
}

/// Lays the form out at its natural final size, then slides it smoothly upward
/// from the bottom edge of the screen with stable text layout and fixed radius.
class RecordSheetMorph extends SingleChildRenderObjectWidget {
  const RecordSheetMorph({
    required this.progress,
    required this.color,
    required this.safeInsets,
    this.sourceRect,
    required super.child,
    super.key,
  });

  final double progress;
  final Color color;
  final EdgeInsets safeInsets;
  final Rect? sourceRect;

  @override
  RenderRecordSheetMorph createRenderObject(BuildContext context) =>
      RenderRecordSheetMorph(progress, color, safeInsets, sourceRect);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderRecordSheetMorph renderObject,
  ) => renderObject
    ..progress = progress
    ..color = color
    ..safeInsets = safeInsets
    ..sourceRect = sourceRect;
}

class RenderRecordSheetMorph extends RenderProxyBox {
  RenderRecordSheetMorph(
    this._progress,
    this._color,
    this._safeInsets,
    this._sourceRect,
  );

  double _progress;
  Color _color;
  EdgeInsets _safeInsets;
  Rect? _sourceRect;

  set progress(double value) {
    if (_progress == value) return;
    _progress = value;
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  set color(Color value) {
    if (_color == value) return;
    _color = value;
    markNeedsPaint();
  }

  set safeInsets(EdgeInsets value) {
    if (_safeInsets == value) return;
    _safeInsets = value;
    markNeedsLayout();
  }

  set sourceRect(Rect? value) {
    if (_sourceRect == value) return;
    _sourceRect = value;
  }

  Rect get targetRect => Rect.fromLTWH(
    _safeInsets.left +
        (size.width - _safeInsets.horizontal - child!.size.width) / 2,
    size.height - _safeInsets.bottom - child!.size.height,
    child!.size.width,
    child!.size.height,
  );

  Rect get visualRect {
    final Rect target = targetRect;
    final double clamped = _progress.clamp(0.0, 1.0);
    final double slideDistance = math.max(
      target.height,
      size.height - target.top,
    );
    return target.shift(Offset(0, slideDistance * (1 - clamped)));
  }

  double get topRadius => 32;

  Matrix4 get _childTransform {
    final Rect rect = visualRect;
    return Matrix4.translationValues(rect.left, rect.top, 0);
  }

  @override
  void performLayout() {
    size = constraints.biggest;
    child?.layout(
      BoxConstraints(
        minWidth: math.max(
          0,
          math.min(640, size.width - _safeInsets.horizontal),
        ),
        maxWidth: math.max(
          0,
          math.min(640, size.width - _safeInsets.horizontal),
        ),
        maxHeight: math.max(
          0,
          math.min(760, size.height - _safeInsets.vertical),
        ),
      ),
      parentUsesSize: true,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (child == null || _progress <= 0 || !visualRect.contains(position)) {
      return false;
    }
    return result.addWithPaintTransform(
      transform: _childTransform,
      position: position,
      hitTest: (BoxHitTestResult result, Offset transformed) =>
          child!.hitTest(result, position: transformed),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.multiply(_childTransform);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null || _progress <= 0) return;
    final Rect rect = visualRect;
    final RRect shape = RRect.fromRectAndCorners(
      rect,
      topLeft: Radius.circular(topRadius),
      topRight: Radius.circular(topRadius),
    );
    final RRect shiftedShape = shape.shift(offset);
    context.canvas.drawShadow(
      Path()..addRRect(shiftedShape),
      Colors.black.withValues(alpha: 0.14 * _progress.clamp(0.0, 1.0)),
      16,
      false,
    );
    context.canvas.drawRRect(shiftedShape, Paint()..color = _color);
    context.pushClipRRect(needsCompositing, offset, rect, shape, (
      context,
      offset,
    ) {
      context.pushTransform(needsCompositing, offset, _childTransform, (
        context,
        offset,
      ) {
        context.paintChild(child!, offset);
      });
    });
  }
}

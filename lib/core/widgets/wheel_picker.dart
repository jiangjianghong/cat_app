import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utils/haptics.dart';

class WheelPicker extends ConsumerStatefulWidget {
  const WheelPicker({
    required this.values,
    required this.value,
    required this.onChanged,
    required this.label,
    super.key,
  }) : assert(values.length > 0);

  final List<String> values;
  final int value;
  final ValueChanged<int> onChanged;
  final String label;

  @override
  ConsumerState<WheelPicker> createState() => _WheelPickerState();
}

class _WheelPickerState extends ConsumerState<WheelPicker> {
  static const double _itemExtent = 42;
  late final FixedExtentScrollController _controller =
      FixedExtentScrollController(initialItem: _value);
  late int _lastSelection = _value;
  bool _syncing = false;
  int? _pendingTarget;

  int get _value => widget.value.clamp(0, widget.values.length - 1);

  @override
  void didUpdateWidget(covariant WheelPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_controller.hasClients) return;
    final int current = _controller.selectedItem;
    if (oldWidget.values.length != widget.values.length ||
        current % widget.values.length != _value) {
      _lastSelection = _value;
      // A parent echo of the selected value must not reset a looping wheel
      // to its first revolution. Date range changes can require a new index.
      final int target = oldWidget.values.length != widget.values.length
          ? _value
          : current + _value - current % widget.values.length;
      final bool schedule = _pendingTarget == null;
      _pendingTarget = target;
      if (schedule) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final int? pending = _pendingTarget;
          _pendingTarget = null;
          if (!mounted || !_controller.hasClients || pending == null) return;
          _syncing = true;
          try {
            _lastSelection = _value;
            _controller.jumpToItem(pending);
          } finally {
            _syncing = false;
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color accent = Theme.of(context).colorScheme.primary;
    return Semantics(
      label: widget.label,
      value: widget.values[_value],
      child: SizedBox(
        height: 128,
        width: 64,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            IgnorePointer(
              child: Container(
                height: _itemExtent,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Icon(Icons.pets, size: 7, color: accent),
                    Icon(Icons.pets, size: 7, color: accent),
                  ],
                ),
              ),
            ),
            ListWheelScrollView.useDelegate(
              controller: _controller,
              physics: const FixedExtentScrollPhysics(),
              itemExtent: _itemExtent,
              diameterRatio: 1.6,
              perspective: 0.004,
              // Paint each item through one cylindrical pass. The built-in
              // magnifier repaints center items into a second clipped layer,
              // which can hide composited children on web renderers.
              useMagnifier: false,
              onSelectedItemChanged: (int index) {
                if (_syncing || index == _lastSelection) return;
                _lastSelection = index;
                widget.onChanged(index);
                ref.read(hapticsProvider).selectionClick();
              },
              childDelegate: _DistanceWheelDelegate(
                values: widget.values,
                controller: _controller,
                itemExtent: _itemExtent,
                initialItem: _value,
                accent: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Raw indices distinguish neighbouring copies of the same looping value.
class _DistanceWheelDelegate extends ListWheelChildDelegate {
  _DistanceWheelDelegate({
    required this.values,
    required this.controller,
    required this.itemExtent,
    required this.initialItem,
    required this.accent,
  });

  final List<String> values;
  final FixedExtentScrollController controller;
  final double itemExtent;
  final int initialItem;
  final Color accent;

  @override
  int? get estimatedChildCount => null;

  @override
  int trueIndexOf(int index) => index % values.length;

  @override
  Widget build(BuildContext context, int index) => AnimatedBuilder(
    animation: controller,
    child: Center(
      child: SizedBox(
        width: 32,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(values[trueIndexOf(index)], maxLines: 1),
        ),
      ),
    ),
    builder: (BuildContext context, Widget? child) {
      final double position = controller.hasClients
          ? controller.offset / itemExtent
          : initialItem.toDouble();
      final double distance = (index - position).abs().clamp(0, 2);
      final double scale = distance <= 1
          ? 1.25 - distance * 0.35
          : 0.9 - (distance - 1) * 0.1;
      return Transform.scale(
        scale: scale,
        child: DefaultTextStyle.merge(
          style: TextStyle(
            fontSize: 20,
            height: 1.1,
            fontWeight: FontWeight.w600,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            // Text alpha provides the distance fade without a compositing
            // layer that the wheel would have to paint more than once.
            color: Color.lerp(
              accent,
              Theme.of(context).colorScheme.onSurface,
              distance.clamp(0, 1),
            )!.withValues(alpha: (1 - distance * 0.325).clamp(0.35, 1)),
          ),
          child: child!,
        ),
      );
    },
  );

  @override
  bool shouldRebuild(covariant _DistanceWheelDelegate oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.initialItem != initialItem ||
      oldDelegate.accent != accent;
}

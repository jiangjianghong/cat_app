import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cat_app/core/utils/haptics.dart';

class WheelPicker extends ConsumerStatefulWidget {
  const WheelPicker({
    required this.values,
    required this.value,
    required this.onChanged,
    required this.label,
    super.key,
  });

  final List<String> values;
  final int value;
  final ValueChanged<int> onChanged;
  final String label;

  @override
  ConsumerState<WheelPicker> createState() => _WheelPickerState();
}

class _WheelPickerState extends ConsumerState<WheelPicker> {
  late final FixedExtentScrollController _controller =
      FixedExtentScrollController(initialItem: widget.value.clamp(0, widget.values.length - 1));

  @override
  void didUpdateWidget(covariant WheelPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && _controller.hasClients) {
      _controller.jumpToItem(widget.value.clamp(0, widget.values.length - 1));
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
      child: SizedBox(
        height: 128,
        width: 64,
        child: ListWheelScrollView.useDelegate(
          controller: _controller,
          itemExtent: 42,
          diameterRatio: 1.6,
          perspective: 0.004,
          useMagnifier: true,
          magnification: 1.25,
          onSelectedItemChanged: (int index) {
            widget.onChanged(index);
            ref.read(hapticsProvider).selectionClick();
          },
          childDelegate: ListWheelChildLoopingListDelegate(
            children: <Widget>[
              for (int i = 0; i < widget.values.length; i++)
                Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: i == widget.value ? accent.withValues(alpha: 0.12) : null,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      child: Text(widget.values[i]),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

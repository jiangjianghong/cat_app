import 'package:flutter/material.dart';

import '../../../core/widgets/wheel_picker.dart';
import '../../../data/models/record_draft.dart';
import 'form_common.dart';

class NumericForm extends StatelessWidget {
  const NumericForm({
    required this.draft,
    this.lastValue,
    this.onChanged,
    super.key,
  });

  final RecordDraft draft;
  final double? lastValue;
  final DraftChanged? onChanged;

  @override
  Widget build(BuildContext context) {
    final spec = draft.type.numeric!;
    final double rawValue = draft.numValue ?? spec.min;
    final double value = rawValue.isFinite
        ? rawValue.clamp(spec.min, spec.max).toDouble()
        : spec.min;
    final int minInteger = spec.min.floor();
    final int maxInteger = spec.max.floor();
    final int integer = value.floor().clamp(minInteger, maxInteger);
    final int minDecimal = integer == minInteger
        ? ((spec.min - minInteger) * 10).round().clamp(0, 9)
        : 0;
    final int maxDecimal = integer == maxInteger
        ? ((spec.max - maxInteger) * 10).round().clamp(0, 9)
        : 9;
    final int decimal = ((value - integer) * 10)
        .round()
        .clamp(minDecimal, maxDecimal);
    final double normalizedValue =
        ((integer * 10 + decimal) / 10).clamp(spec.min, spec.max).toDouble();
    final double? usableLast =
        lastValue != null &&
            lastValue!.isFinite &&
            lastValue! >= spec.min &&
            lastValue! <= spec.max
        ? double.parse(lastValue!.toStringAsFixed(1))
        : null;

    void stepBy(int tenths) {
      final double next = (((normalizedValue * 10).round() + tenths) / 10)
          .clamp(spec.min, spec.max)
          .toDouble();
      onChanged?.call(draft.copyWith(numValue: next));
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                IconButton(
                  key: const ValueKey<String>('numeric-step-down'),
                  tooltip: '减少 ${spec.step.toStringAsFixed(1)} ${spec.unit}',
                  onPressed:
                      normalizedValue > spec.min ? () => stepBy(-1) : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                WheelPicker(
                  values: <String>[
                    for (int i = minInteger; i <= maxInteger; i++) '$i',
                  ],
                  value: integer - minInteger,
                  label: '${draft.type.label}整数',
                  onChanged: (int index) {
                    final int nextInt = minInteger + index;
                    final double nextValue = (nextInt + decimal / 10)
                        .clamp(spec.min, spec.max)
                        .toDouble();
                    onChanged?.call(draft.copyWith(numValue: nextValue));
                  },
                ),
                const Text(
                  '.',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
                ),
                WheelPicker(
                  values: <String>[
                    for (int i = minDecimal; i <= maxDecimal; i++) '$i',
                  ],
                  value: decimal - minDecimal,
                  label: '${draft.type.label}小数',
                  onChanged: (int index) {
                    final double nextValue =
                        (integer + (minDecimal + index) / 10)
                            .clamp(spec.min, spec.max)
                            .toDouble();
                    onChanged?.call(draft.copyWith(numValue: nextValue));
                  },
                ),
                const SizedBox(width: 4),
                Text(spec.unit, style: Theme.of(context).textTheme.titleMedium),
                IconButton(
                  key: const ValueKey<String>('numeric-step-up'),
                  tooltip: '增加 ${spec.step.toStringAsFixed(1)} ${spec.unit}',
                  onPressed:
                      normalizedValue < spec.max ? () => stepBy(1) : null,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ),
          ),
        ),
        if (usableLast != null &&
            (usableLast - normalizedValue).abs() >= 0.05) ...<Widget>[
          const SizedBox(height: 8),
          ActionChip(
            key: const ValueKey<String>('numeric-use-last'),
            avatar: const Icon(Icons.history, size: 16),
            label: Text(
              '沿用上次 ${usableLast.toStringAsFixed(1)} ${spec.unit}',
            ),
            onPressed: () =>
                onChanged?.call(draft.copyWith(numValue: usableLast)),
          ),
        ],
      ],
    );
  }
}

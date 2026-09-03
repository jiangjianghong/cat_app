import 'package:flutter/material.dart';

import '../../../core/widgets/wheel_picker.dart';
import '../../../data/models/record_draft.dart';
import 'form_common.dart';

class NumericForm extends StatelessWidget {
  const NumericForm({required this.draft, this.onChanged, super.key});

  final RecordDraft draft;
  final DraftChanged? onChanged;

  @override
  Widget build(BuildContext context) {
    final spec = draft.type.numeric!;
    final double value = draft.numValue ?? spec.min;
    final int integer = value.floor();
    final int decimal = ((value - integer) * 10).round().clamp(0, 9);
    final int maxInteger = spec.max.floor();
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        WheelPicker(
          values: <String>[for (int i = spec.min.floor(); i <= maxInteger; i++) '$i'],
          value: integer - spec.min.floor(),
          label: '${draft.type.label}整数',
          onChanged: (int index) => onChanged?.call(
                draft.copyWith(numValue: spec.min.floor() + index + decimal / 10),
              ),
        ),
        const Text('.', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600)),
        WheelPicker(
          values: <String>[for (int i = 0; i < 10; i++) '$i'],
          value: decimal,
          label: '${draft.type.label}小数',
          onChanged: (int next) => onChanged?.call(
                draft.copyWith(numValue: integer + next / 10),
              ),
        ),
        const SizedBox(width: 8),
        Text(spec.unit, style: Theme.of(context).textTheme.titleMedium),
      ],
    );
  }
}

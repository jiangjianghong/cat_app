import 'record_draft.dart';
import 'record_type.dart';

class RecordValidation {
  const RecordValidation(this.errors);

  final Map<String, String> errors;
  bool get isValid => errors.isEmpty;
}

RecordValidation validateRecordDraft(RecordDraft draft, DateTime now) {
  final Map<String, String> errors = <String, String>{};
  if (draft.occurredAt.isAfter(now)) {
    errors['occurredAt'] = '不能记录未来时间';
  }

  switch (draft.type.form) {
    case RecordFormKind.numeric:
      final NumericSpec spec = draft.type.numeric!;
      final double? value = draft.numValue;
      if (value == null || !value.isFinite || value < spec.min || value > spec.max) {
        errors['numValue'] = '请输入 ${spec.min.toStringAsFixed(1)}–${spec.max.toStringAsFixed(1)} ${spec.unit}';
      }
    case RecordFormKind.segmented:
      if (!draft.type.options.any((RecordOption option) => option.key == draft.vaccineKind)) {
        errors['option'] = '请选择疫苗种类';
      }
    case RecordFormKind.narrative:
      if (draft.mood == null &&
          draft.textValue == null &&
          draft.totalPhotoCount == 0) {
        errors['diary'] = '请填写心情、正文或添加照片';
      }
    case RecordFormKind.composite:
      if (!draft.type.options.any((RecordOption option) => option.key == draft.anomalyKind)) {
        errors['option'] = '请选择异常类型';
      }
      if (draft.anomalyKind == 'other' && draft.textValue == null) {
        errors['textValue'] = '请补充异常描述';
      }
    case RecordFormKind.chips:
      if (draft.type == RecordType.foodChange) {
        if (draft.foodWeightInvalid) {
          errors['foodWeight'] = '请输入有效的粮食重量';
        } else if (draft.extra.containsKey('foodWeight') &&
            draft.extra['foodWeight'] != null) {
          final double? weight = draft.foodWeight;
          if (weight == null ||
              !weight.isFinite ||
              weight <= 0 ||
              weight > 100000) {
            errors['foodWeight'] = '请输入大于 0 的粮食重量';
          }
        }
      }
    case RecordFormKind.timeOnly:
      break;
  }
  return RecordValidation(Map<String, String>.unmodifiable(errors));
}

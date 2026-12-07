import 'package:flutter/foundation.dart';

import '../db/database.dart';
import 'record_payload.dart';
import 'record_type.dart';

@immutable
class RecordPresentation {
  const RecordPresentation({
    required this.recordId,
    required this.catId,
    required this.type,
    required this.occurredAt,
    required this.primarySummary,
    required this.details,
    required this.photoPaths,
    this.note,
    this.numericValue,
    this.createdAt,
    this.createdBy,
  });

  final String recordId;
  final String catId;
  final RecordType type;
  final DateTime occurredAt;
  final DateTime? createdAt;
  final String? createdBy;
  final String primarySummary;
  final Map<String, String> details;
  final List<String> photoPaths;
  final String? note;

  /// Raw finite input for statistics; the display summary may be rounded.
  final double? numericValue;

  static RecordPresentation? fromRecord(
    CatRecord record, {
    void Function(String message)? onDiagnostic,
  }) {
    final RecordType? type = RecordType.fromStorageKey(record.type);
    if (type == null) {
      final String message =
          'Unknown record type: ${record.type} (${record.id})';
      if (onDiagnostic != null) {
        onDiagnostic(message);
      } else if (kDebugMode) {
        debugPrint(message);
      }
      return null;
    }
    final ParsedRecordPayload payload = ParsedRecordPayload.parse(record);
    final String? text = _nonEmptyString(record.textValue);
    final double? numericValue =
        type.numeric != null && record.numValue?.isFinite == true
        ? record.numValue
        : null;
    final Map<String, String> details = <String, String>{};
    final String primarySummary;
    switch (type.form) {
      case RecordFormKind.numeric:
        primarySummary = numericValue == null
            ? '未记录数值'
            : '${numericValue.toStringAsFixed(1)} ${type.numeric!.unit}';
      case RecordFormKind.chips:
        if (type == RecordType.foodChange) {
          final String? actionLabel = switch (payload.extra['foodAction']) {
            'refill' => '添粮',
            'switch' => '换粮',
            _ => null,
          };
          final Object? rawWeight = payload.extra['foodWeight'];
          final double? weight = rawWeight is num && rawWeight.isFinite && rawWeight > 0
              ? rawWeight.toDouble()
              : null;
          final String unit = payload.extra['foodWeightUnit'] == 'kg'
              ? 'kg'
              : 'g';
          final String? weightLabel = weight == null
              ? null
              : '${_formatWeight(weight)} $unit';
          if (actionLabel != null) details['操作'] = actionLabel;
          if (text != null) details[type.entryLabel ?? '粮食品牌'] = text;
          if (weightLabel != null) details['重量'] = weightLabel;
          final List<String> parts = <String>[
            ?actionLabel,
            ?text,
            ?weightLabel,
          ];
          primarySummary = parts.isEmpty ? '已记录' : parts.join(' · ');
        } else {
          primarySummary = text ?? '已记录';
          if (text != null) details[type.entryLabel ?? '内容'] = text;
        }
      case RecordFormKind.segmented:
        final String label = _optionLabel(
          type,
          payload.extra['vaccineKind'],
          '其他',
        );
        primarySummary = label;
        details['疫苗种类'] = label;
      case RecordFormKind.timeOnly:
        primarySummary = '已完成';
      case RecordFormKind.composite:
        final String label = _optionLabel(
          type,
          payload.extra['anomalyKind'],
          '未分类',
        );
        primarySummary = label;
        details['异常类型'] = label;
        if (text != null) details['描述'] = text;
      case RecordFormKind.narrative:
        final String label = _optionLabel(type, payload.extra['mood'], '未标记');
        primarySummary = text ?? label;
        details['心情'] = label;
        if (text != null) details['正文'] = text;
    }
    return RecordPresentation(
      recordId: record.id,
      catId: record.catId,
      type: type,
      occurredAt: DateTime.fromMillisecondsSinceEpoch(record.occurredAt),
      createdAt: DateTime.fromMillisecondsSinceEpoch(record.createdAt),
      createdBy: record.createdBy,
      primarySummary: primarySummary,
      numericValue: numericValue,
      details: Map<String, String>.unmodifiable(details),
      photoPaths: payload.photoPaths,
      note: _nonEmptyString(payload.extra['note']),
    );
  }

  static String _optionLabel(RecordType type, Object? key, String fallback) {
    if (key is! String) return fallback;
    for (final RecordOption option in type.options) {
      if (option.key == key) return option.label;
    }
    return fallback;
  }

  static String? _nonEmptyString(Object? value) {
    if (value is! String) return null;
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String _formatWeight(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }
}

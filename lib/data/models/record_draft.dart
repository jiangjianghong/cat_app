import 'package:flutter/foundation.dart';

import '../db/database.dart';
import '../photo/pending_photo.dart';
import 'record_payload.dart';
import 'record_type.dart';

const Object _unset = Object();

@immutable
class RecordDraft {
  const RecordDraft({
    required this.catId,
    required this.type,
    required this.occurredAt,
    this.recordId,
    this.numValue,
    this.textValue,
    this.extra = const <String, Object?>{},
    this.note,
    this.existingPhotoPaths = const <String>[],
    this.pendingPhotos = const <PendingPhoto>[],
    this.isSubmitting = false,
  });

  factory RecordDraft.initial({
    required String catId,
    required RecordType type,
    required DateTime now,
    double? initialNumValue,
  }) {
    final double? fallback =
        initialNumValue ??
        switch (type) {
          RecordType.weight => 4.0,
          RecordType.temperature => 38.5,
          _ => null,
        };
    final Map<String, Object?> initialExtra = type == RecordType.foodChange
        ? const <String, Object?>{'foodAction': 'refill', 'foodWeightUnit': 'g'}
        : const <String, Object?>{};
    return RecordDraft(
      catId: catId,
      type: type,
      occurredAt: now,
      numValue: fallback,
      extra: initialExtra,
    );
  }

  factory RecordDraft.fromRecord(CatRecord record) {
    final RecordType? type = RecordType.fromStorageKey(record.type);
    if (type == null) {
      throw ArgumentError.value(record.type, 'record.type', '未知的记录类型');
    }
    final ParsedRecordPayload payload = ParsedRecordPayload.parse(record);
    final Map<String, Object?> extra = <String, Object?>{...payload.extra};
    final Object? rawNote = extra.remove('note');
    final String? note = rawNote is String ? _normalize(rawNote) : null;
    return RecordDraft(
      recordId: record.id,
      catId: record.catId,
      type: type,
      occurredAt: DateTime.fromMillisecondsSinceEpoch(
        record.occurredAt,
      ).toLocal(),
      numValue: record.numValue != null && record.numValue!.isFinite
          ? record.numValue
          : (type.numeric != null
                ? (type == RecordType.weight ? 4.0 : 38.5)
                : null),
      textValue: _normalize(record.textValue),
      extra: Map<String, Object?>.unmodifiable(extra),
      note: note,
      existingPhotoPaths: List<String>.unmodifiable(
        payload.photoPaths.take(6),
      ),
    );
  }

  /// 非空表示正在编辑已有记录；null 表示新建记录。
  final String? recordId;
  final String catId;
  final RecordType type;
  final DateTime occurredAt;
  final double? numValue;
  final String? textValue;
  final Map<String, Object?> extra;
  final String? note;

  /// 编辑模式下已保存到本地存储的照片逻辑路径。
  final List<String> existingPhotoPaths;
  final List<PendingPhoto> pendingPhotos;
  final bool isSubmitting;

  bool get isEditing => recordId != null;

  int get totalPhotoCount => existingPhotoPaths.length + pendingPhotos.length;

  RecordDraft copyWith({
    Object? occurredAt = _unset,
    Object? numValue = _unset,
    Object? textValue = _unset,
    Object? extra = _unset,
    Object? note = _unset,
    Object? existingPhotoPaths = _unset,
    Object? pendingPhotos = _unset,
    Object? isSubmitting = _unset,
  }) {
    final String? normalizedText = textValue == _unset
        ? this.textValue
        : _normalize(textValue as String?);
    final String? normalizedNote = note == _unset
        ? this.note
        : _normalize(note as String?);
    final List<String> existingPhotos = existingPhotoPaths == _unset
        ? this.existingPhotoPaths
        : List<String>.unmodifiable(
            (existingPhotoPaths as Iterable<String>).take(6),
          );
    final int remaining = (6 - existingPhotos.length).clamp(0, 6);
    final List<PendingPhoto> photos = pendingPhotos == _unset
        ? this.pendingPhotos.length <= remaining
              ? this.pendingPhotos
              : List<PendingPhoto>.unmodifiable(
                  this.pendingPhotos.take(remaining),
                )
        : List<PendingPhoto>.unmodifiable(
            (pendingPhotos as Iterable<PendingPhoto>).take(remaining),
          );
    return RecordDraft(
      recordId: recordId,
      catId: catId,
      type: type,
      occurredAt: occurredAt == _unset
          ? this.occurredAt
          : occurredAt as DateTime,
      numValue: numValue == _unset
          ? this.numValue
          : (numValue as num?)?.toDouble(),
      textValue: normalizedText,
      extra: extra == _unset
          ? this.extra
          : Map<String, Object?>.unmodifiable(extra as Map<String, Object?>),
      note: normalizedNote,
      existingPhotoPaths: existingPhotos,
      pendingPhotos: photos,
      isSubmitting: isSubmitting == _unset
          ? this.isSubmitting
          : isSubmitting as bool,
    );
  }

  String? get vaccineKind => extra['vaccineKind'] as String?;
  String? get mood => extra['mood'] as String?;
  String? get anomalyKind => extra['anomalyKind'] as String?;
  String? get foodAction =>
      extra['foodAction'] is String ? extra['foodAction'] as String : null;
  double? get foodWeight =>
      extra['foodWeight'] is num ? (extra['foodWeight'] as num).toDouble() : null;
  String get foodWeightUnit => extra['foodWeightUnit'] == 'kg' ? 'kg' : 'g';
  bool get foodWeightInvalid => extra['foodWeightInvalid'] == true;

  static String? _normalize(String? value) {
    final String? trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}

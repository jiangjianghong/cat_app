import 'package:flutter/foundation.dart';

import '../photo/pending_photo.dart';
import 'record_type.dart';

const Object _unset = Object();

@immutable
class RecordDraft {
  const RecordDraft({
    required this.catId,
    required this.type,
    required this.occurredAt,
    this.numValue,
    this.textValue,
    this.extra = const <String, Object?>{},
    this.note,
    this.pendingPhotos = const <PendingPhoto>[],
    this.isSubmitting = false,
  });

  factory RecordDraft.initial({
    required String catId,
    required RecordType type,
    required DateTime now,
    double? initialNumValue,
  }) {
    final double? fallback = initialNumValue ?? switch (type) {
      RecordType.weight => 4.0,
      RecordType.temperature => 38.5,
      _ => null,
    };
    return RecordDraft(catId: catId, type: type, occurredAt: now, numValue: fallback);
  }

  final String catId;
  final RecordType type;
  final DateTime occurredAt;
  final double? numValue;
  final String? textValue;
  final Map<String, Object?> extra;
  final String? note;
  final List<PendingPhoto> pendingPhotos;
  final bool isSubmitting;

  RecordDraft copyWith({
    Object? occurredAt = _unset,
    Object? numValue = _unset,
    Object? textValue = _unset,
    Object? extra = _unset,
    Object? note = _unset,
    Object? pendingPhotos = _unset,
    Object? isSubmitting = _unset,
  }) {
    final String? normalizedText = textValue == _unset
        ? this.textValue
        : _normalize(textValue as String?);
    final String? normalizedNote = note == _unset ? this.note : _normalize(note as String?);
    final List<PendingPhoto> photos = pendingPhotos == _unset
        ? this.pendingPhotos
        : List<PendingPhoto>.unmodifiable(
            (pendingPhotos as Iterable<PendingPhoto>).take(6),
          );
    return RecordDraft(
      catId: catId,
      type: type,
      occurredAt: occurredAt == _unset ? this.occurredAt : occurredAt as DateTime,
      numValue: numValue == _unset
          ? this.numValue
          : (numValue as num?)?.toDouble(),
      textValue: normalizedText,
      extra: extra == _unset
          ? this.extra
          : Map<String, Object?>.unmodifiable(extra as Map<String, Object?>),
      note: normalizedNote,
      pendingPhotos: photos,
      isSubmitting: isSubmitting == _unset ? this.isSubmitting : isSubmitting as bool,
    );
  }

  String? get vaccineKind => extra['vaccineKind'] as String?;
  String? get mood => extra['mood'] as String?;
  String? get anomalyKind => extra['anomalyKind'] as String?;

  static String? _normalize(String? value) {
    final String? trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}

import '../db/database.dart';
import '../models/record_draft.dart';
import '../photo/photo_store.dart';
import '../repositories/record_repository.dart';

class RecordSubmissionException implements Exception {
  const RecordSubmissionException(this.cause, this.stackTrace);

  final Object cause;
  final StackTrace stackTrace;

  @override
  String toString() => 'RecordSubmissionException: $cause';
}

class RecordSubmissionService {
  const RecordSubmissionService(this._records, this._photos);

  final RecordRepository _records;
  final PhotoStore _photos;

  Future<CatRecord> submit(RecordDraft draft) async {
    final List<String> newPaths = <String>[];
    Set<String> removedPhotoPaths = const <String>{};
    late final CatRecord saved;
    try {
      if (draft.pendingPhotos.isNotEmpty) {
        newPaths.addAll(await _photos.commit(draft.pendingPhotos));
      }
      final Map<String, Object?> extra = <String, Object?>{...draft.extra};
      extra.remove('foodWeightInvalid');
      if (extra['foodWeight'] == null) {
        extra.remove('foodWeight');
        extra.remove('foodWeightUnit');
      }
      if (draft.note != null) {
        extra['note'] = draft.note;
      } else {
        extra.remove('note');
      }
      if (draft.recordId == null) {
        saved = await _records.add(
          catId: draft.catId,
          type: draft.type,
          occurredAt: draft.occurredAt,
          numValue: draft.numValue,
          textValue: draft.textValue,
          extra: extra.isEmpty ? null : extra,
          photoPaths: newPaths.isEmpty ? null : newPaths,
        );
      } else {
        final List<String> mergedPhotos = <String>[
          ...draft.existingPhotoPaths,
          ...newPaths,
        ];
        final result = await _records.update(
          id: draft.recordId!,
          occurredAt: draft.occurredAt,
          numValue: draft.numValue,
          textValue: draft.textValue,
          extra: extra.isEmpty ? null : extra,
          photoPaths: mergedPhotos.isEmpty ? null : mergedPhotos,
        );
        saved = result.record;
        removedPhotoPaths = result.removedPhotoPaths;
      }
    } catch (error, stackTrace) {
      await _deleteBestEffort(newPaths);
      throw RecordSubmissionException(error, stackTrace);
    }

    if (removedPhotoPaths.isNotEmpty) {
      await _deleteBestEffort(removedPhotoPaths);
    }
    return saved;
  }

  Future<void> delete(String recordId) async {
    final Set<String> photos;
    try {
      photos = await _records.softDeleteAndCollectPhotos(recordId);
    } catch (error, stackTrace) {
      throw RecordSubmissionException(error, stackTrace);
    }
    if (photos.isNotEmpty) {
      await _deleteBestEffort(photos);
    }
  }

  Future<void> _deleteBestEffort(Iterable<String> paths) async {
    for (final String path in paths.toSet()) {
      if (path.trim().isEmpty) continue;
      try {
        await _photos.delete(path);
      } catch (_) {
        // Continue compensating other files; startup cleanup retries leftovers.
      }
    }
  }
}

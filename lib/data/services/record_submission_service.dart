import '../models/record_draft.dart';
import '../db/database.dart';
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
    final List<String> paths = <String>[];
    try {
      paths.addAll(await _photos.commit(draft.pendingPhotos));
      final Map<String, Object?> extra = <String, Object?>{...draft.extra};
      if (draft.note != null) extra['note'] = draft.note;
      return await _records.add(
        catId: draft.catId,
        type: draft.type,
        occurredAt: draft.occurredAt,
        numValue: draft.numValue,
        textValue: draft.textValue,
        extra: extra.isEmpty ? null : extra,
        photoPaths: paths.isEmpty ? null : paths,
      );
    } catch (error, stackTrace) {
      await _photos.deleteMany(paths);
      throw RecordSubmissionException(error, stackTrace);
    }
  }
}

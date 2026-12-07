import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../models/record_draft.dart';
import '../models/record_type.dart';
import '../models/record_validation.dart';
import '../photo/pending_photo.dart';
import '../providers.dart';

class RecordFormArgs {
  const RecordFormArgs({
    required this.catId,
    required this.type,
    required this.initialNow,
    this.initialNumValue,
    this.initialRecord,
  });

  final String catId;
  final RecordType type;
  final DateTime initialNow;
  final double? initialNumValue;
  final CatRecord? initialRecord;
}

class RecordFormController extends Notifier<RecordDraft> {
  RecordFormController(this.args);

  final RecordFormArgs args;
  Future<CatRecord>? _submission;

  @override
  RecordDraft build() {
    final CatRecord? editing = args.initialRecord;
    if (editing != null) {
      return RecordDraft.fromRecord(editing);
    }
    return RecordDraft.initial(
      catId: args.catId,
      type: args.type,
      now: args.initialNow,
      initialNumValue: args.initialNumValue,
    );
  }

  bool get _isLocked => _submission != null || state.isSubmitting;

  void setNumValue(double? value) {
    if (_isLocked) return;
    state = state.copyWith(numValue: value);
  }

  void replaceDraft(RecordDraft next) {
    if (_isLocked) return;
    state = next.copyWith(isSubmitting: state.isSubmitting);
  }

  void setTextValue(String? value) {
    if (_isLocked) return;
    state = state.copyWith(textValue: value);
  }

  void setOccurredAt(DateTime value) {
    if (_isLocked) return;
    state = state.copyWith(occurredAt: value);
  }

  void setExtra(String key, Object? value) {
    if (_isLocked) return;
    final Map<String, Object?> extra = <String, Object?>{...state.extra};
    if (value == null) {
      extra.remove(key);
    } else {
      extra[key] = value;
    }
    state = state.copyWith(extra: extra);
  }

  void setNote(String? value) {
    if (_isLocked) return;
    state = state.copyWith(note: value);
  }

  void addPendingPhotos(Iterable<PendingPhoto> photos) {
    if (_isLocked) return;
    state = state.copyWith(
      pendingPhotos: <PendingPhoto>[...state.pendingPhotos, ...photos],
    );
  }

  void removePendingPhoto(int index) {
    if (_isLocked || index < 0 || index >= state.pendingPhotos.length) return;
    final List<PendingPhoto> photos = <PendingPhoto>[...state.pendingPhotos]
      ..removeAt(index);
    state = state.copyWith(pendingPhotos: photos);
  }

  void removeExistingPhoto(int index) {
    if (_isLocked || index < 0 || index >= state.existingPhotoPaths.length) {
      return;
    }
    final List<String> photos = <String>[...state.existingPhotoPaths]
      ..removeAt(index);
    state = state.copyWith(existingPhotoPaths: photos);
  }

  Future<CatRecord> submit() async {
    final Future<CatRecord>? pending = _submission;
    if (pending != null) return pending;
    final RecordDraft draft = state;
    final RecordValidation validation = validateRecordDraft(
      draft,
      DateTime.now(),
    );
    if (!validation.isValid) throw RecordValidationException(validation);
    final service = ref.read(recordSubmissionServiceProvider);
    state = draft.copyWith(isSubmitting: true);
    try {
      final Future<CatRecord> submission = service.submit(draft);
      _submission = submission;
      return await submission;
    } finally {
      _submission = null;
      if (ref.mounted) state = state.copyWith(isSubmitting: false);
    }
  }
}

class RecordValidationException implements Exception {
  const RecordValidationException(this.validation);

  final RecordValidation validation;
}

final recordFormProvider = NotifierProvider.autoDispose
    .family<RecordFormController, RecordDraft, RecordFormArgs>(
      RecordFormController.new,
    );

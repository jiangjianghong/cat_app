import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/haptics.dart';
import '../models/record_draft.dart';
import '../models/record_type.dart';
import '../models/record_validation.dart';
import '../photo/pending_photo.dart';
import '../db/database.dart';
import '../providers.dart';

class RecordFormArgs {
  const RecordFormArgs({required this.catId, required this.type, required this.initialNow});

  final String catId;
  final RecordType type;
  final DateTime initialNow;
}

class RecordFormController extends Notifier<RecordDraft> {
  RecordFormController(this.args);

  final RecordFormArgs args;

  @override
  RecordDraft build() => RecordDraft.initial(
        catId: args.catId,
        type: args.type,
        now: args.initialNow,
      );

  void setNumValue(double? value) => state = state.copyWith(numValue: value);
  void replaceDraft(RecordDraft next) => state = next;
  void setTextValue(String? value) => state = state.copyWith(textValue: value);
  void setOccurredAt(DateTime value) => state = state.copyWith(occurredAt: value);
  void setExtra(String key, Object? value) {
    final Map<String, Object?> extra = <String, Object?>{...state.extra};
    if (value == null) {
      extra.remove(key);
    } else {
      extra[key] = value;
    }
    state = state.copyWith(extra: extra);
  }

  void setNote(String? value) => state = state.copyWith(note: value);

  void addPendingPhotos(Iterable<PendingPhoto> photos) => state = state.copyWith(
        pendingPhotos: <PendingPhoto>[...state.pendingPhotos, ...photos],
      );

  void removePendingPhoto(int index) {
    final List<PendingPhoto> photos = <PendingPhoto>[...state.pendingPhotos]..removeAt(index);
    state = state.copyWith(pendingPhotos: photos);
  }

  Future<CatRecord> submit() async {
    final RecordValidation validation = validateRecordDraft(state, DateTime.now());
    if (!validation.isValid) throw RecordValidationException(validation);
    state = state.copyWith(isSubmitting: true);
    try {
      return await ref.read(recordSubmissionServiceProvider).submit(state);
    } finally {
      state = state.copyWith(isSubmitting: false);
    }
  }
}

class RecordValidationException implements Exception {
  const RecordValidationException(this.validation);

  final RecordValidation validation;
}

final recordFormProvider = NotifierProvider.family<RecordFormController, RecordDraft, RecordFormArgs>(
  RecordFormController.new,
);

final hapticsProvider = Provider<Haptics>((Ref ref) => const SystemHaptics());

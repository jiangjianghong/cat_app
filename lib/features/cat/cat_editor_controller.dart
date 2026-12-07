import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/database.dart';
import '../../data/models/cat_draft.dart';
import '../../data/providers.dart';
import '../../data/repositories/cat_repository.dart';
import '../settings/app_settings.dart';

@immutable
class CatEditorState {
  const CatEditorState({
    required this.draft,
    required this.isSaving,
    this.existingAvatarPath,
    this.saveError,
  });

  final CatDraft draft;
  final bool isSaving;
  final String? existingAvatarPath;
  final Object? saveError;
}

class CatDraftValidationException implements Exception {
  const CatDraftValidationException(this.validation);

  final CatDraftValidation validation;
}

final catEditorControllerProvider = AsyncNotifierProvider.autoDispose
    .family<CatEditorController, CatEditorState, String?>(
      CatEditorController.new,
      retry: (int retryCount, Object error) => null,
    );

class CatEditorController extends AsyncNotifier<CatEditorState> {
  CatEditorController(this.catId);

  final String? catId;

  @override
  Future<CatEditorState> build() async {
    if (catId == null) {
      return CatEditorState(draft: CatDraft.empty(), isSaving: false);
    }
    final Cat? cat = await ref.watch(catRepositoryProvider).getById(catId!);
    if (cat == null) throw CatNotFoundException(catId!);
    return CatEditorState(
      draft: CatDraft.fromCat(cat),
      isSaving: false,
      existingAvatarPath: cat.avatarPath,
    );
  }

  void replaceDraft(CatDraft draft) {
    final CatEditorState? current = state.value;
    if (current == null || current.isSaving) return;
    state = AsyncData<CatEditorState>(
      CatEditorState(
        draft: draft,
        isSaving: false,
        existingAvatarPath: current.existingAvatarPath,
      ),
    );
  }

  Future<Cat?> save({required DateTime today}) async {
    final CatEditorState? current = state.value;
    if (current == null || current.isSaving) return null;
    final CatDraftValidation validation = current.draft.validate(today);
    if (!validation.isValid) {
      state = AsyncData<CatEditorState>(
        CatEditorState(
          draft: current.draft,
          isSaving: false,
          existingAvatarPath: current.existingAvatarPath,
          saveError: CatDraftValidationException(validation),
        ),
      );
      return null;
    }
    state = AsyncData<CatEditorState>(
      CatEditorState(
        draft: current.draft,
        isSaving: true,
        existingAvatarPath: current.existingAvatarPath,
      ),
    );
    try {
      final service = ref.read(catProfileServiceProvider);
      final Map<String, int>? defaultIntervals = catId == null
          ? ref.read(appSettingsProvider).value?.defaultIntervals
          : null;
      final Cat cat = catId == null
          ? await service.create(
              current.draft,
              today: today,
              defaultIntervals: defaultIntervals,
            )
          : await service.update(catId!, current.draft, today: today);
      if (ref.mounted) {
        state = AsyncData<CatEditorState>(
          CatEditorState(
            draft: current.draft,
            isSaving: false,
            existingAvatarPath: cat.avatarPath,
          ),
        );
      }
      return cat;
    } on Object catch (error) {
      if (ref.mounted) {
        state = AsyncData<CatEditorState>(
          CatEditorState(
            draft: current.draft,
            isSaving: false,
            existingAvatarPath: current.existingAvatarPath,
            saveError: error,
          ),
        );
      }
      return null;
    }
  }
}

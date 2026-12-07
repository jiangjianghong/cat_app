import '../db/database.dart';
import '../models/cat_draft.dart';
import '../photo/photo_store.dart';
import '../repositories/cat_repository.dart';
import '../repositories/record_repository.dart';

class CatProfileException implements Exception {
  const CatProfileException(this.cause, this.stackTrace);

  final Object cause;
  final StackTrace stackTrace;

  @override
  String toString() => 'CatProfileException: $cause';
}

/// Coordinates profile rows and avatar files without deleting a live old avatar.
class CatProfileService {
  const CatProfileService(this._cats, this._records, this._photos);

  final CatRepository _cats;
  final RecordRepository _records;
  final PhotoStore _photos;

  Future<Cat> create(
    CatDraft draft, {
    required DateTime today,
    Map<String, int>? defaultIntervals,
  }) => _save(
    null,
    draft,
    today: today,
    defaultIntervals: defaultIntervals,
  );

  Future<Cat> update(String catId, CatDraft draft, {required DateTime today}) =>
      _save(catId, draft, today: today);

  Future<Cat> _save(
    String? catId,
    CatDraft draft, {
    required DateTime today,
    Map<String, int>? defaultIntervals,
  }) async {
    final List<String> newPaths = <String>[];
    String? oldAvatar;
    bool updateAvatar = false;
    late final Cat saved;
    try {
      final CatDraft normalized = draft.normalized();
      final CatDraftValidation validation = normalized.validate(today);
      if (!validation.isValid) {
        throw ArgumentError.value(
          validation.errors,
          'draft',
          'Invalid cat profile',
        );
      }
      if (catId != null) {
        final Cat? existing = await _cats.getById(catId);
        if (existing == null) throw CatNotFoundException(catId);
        oldAvatar = existing.avatarPath;
      }

      updateAvatar = normalized.avatarChange is! KeepCatAvatar;
      final String? avatarPath;
      switch (normalized.avatarChange) {
        case KeepCatAvatar():
          avatarPath = oldAvatar;
        case RemoveCatAvatar():
          avatarPath = null;
        case ReplaceCatAvatar(:final photo):
          newPaths.addAll(await _photos.commit(<PendingPhoto>[photo]));
          if (newPaths.length != 1 || newPaths.single.trim().isEmpty) {
            throw StateError('Avatar commit must return one non-empty path');
          }
          avatarPath = newPaths.single;
      }

      if (catId == null) {
        saved = await _cats.create(
          name: normalized.name,
          gender: normalized.gender,
          isNeutered: normalized.isNeutered,
          themeColorIndex: normalized.themeColorIndex,
          avatarPath: avatarPath,
          birthday: normalized.birthday,
          breed: normalized.breed,
          adoptedAt: normalized.adoptedAt,
          defaultIntervals: defaultIntervals,
        );
      } else {
        saved = await _cats.update(
          id: catId,
          name: normalized.name,
          gender: normalized.gender,
          isNeutered: normalized.isNeutered,
          themeColorIndex: normalized.themeColorIndex,
          avatarPath: avatarPath,
          updateAvatar: updateAvatar,
          birthday: normalized.birthday,
          breed: normalized.breed,
          adoptedAt: normalized.adoptedAt,
        );
      }
    } catch (error, stackTrace) {
      await _deleteBestEffort(
        newPaths.where((String path) => path != oldAvatar),
      );
      throw CatProfileException(error, stackTrace);
    }

    if (updateAvatar && oldAvatar != null && oldAvatar != saved.avatarPath) {
      await _deleteBestEffort(<String>[oldAvatar]);
    }
    return saved;
  }

  Future<CatDeletionPreview> deletionPreview(String catId) =>
      _cats.deletionPreview(catId);

  Future<DeletedCatData> delete(String catId) async {
    final DeletedCatData deleted;
    try {
      deleted = await _cats.softDeleteCascade(catId);
    } catch (error, stackTrace) {
      throw CatProfileException(error, stackTrace);
    }
    await _deleteBestEffort(deleted.photoPaths);
    return deleted;
  }

  Future<void> cleanOrphans({
    Set<String> extraReferencedPaths = const <String>{},
  }) async {
    final Set<String> referenced = <String>{
      ...await _cats.referencedAvatarPaths(),
      ...await _records.referencedPhotoPaths(),
      ...extraReferencedPaths,
    };
    await _photos.cleanOrphans(referenced);
  }

  Future<void> _deleteBestEffort(Iterable<String> paths) async {
    for (final String path in paths.toSet()) {
      if (path.trim().isEmpty) continue;
      try {
        await _photos.delete(path);
      } catch (_) {
        // A future orphan sweep retries failed cleanup without undoing the DB.
      }
    }
  }
}

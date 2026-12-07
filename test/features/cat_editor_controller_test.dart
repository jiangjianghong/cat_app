import 'dart:async';

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/cat_draft.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/data/services/cat_profile_service.dart';
import 'package:cat_app/features/cat/cat_editor_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/photo_store_test.dart' show MemoryPhotoStore;
import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late ControlledCatProfileService service;
  final DateTime today = DateTime(2026, 9, 8);

  setUp(() {
    db = createTestDatabase();
    service = ControlledCatProfileService(db);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        catProfileServiceProvider.overrideWithValue(service),
      ],
    );
    container.listen(catEditorControllerProvider(null), (_, _) {});
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('saving twice while pending submits only the first request', () async {
    await container.read(catEditorControllerProvider(null).future);
    final CatEditorController controller = container.read(
      catEditorControllerProvider(null).notifier,
    );
    controller.replaceDraft(CatDraft.empty().copyWith(name: '咕噜'));
    service.gate = Completer<Cat>();
    final Future<Cat?> first = controller.save(today: today);
    expect(await controller.save(today: today), isNull);
    expect(service.createCalls, 1);
    final Cat cat = await CatRepository(db).create(name: '咕噜');
    service.gate!.complete(cat);
    expect(await first, cat);
    expect(
      container.read(catEditorControllerProvider(null)).requireValue.isSaving,
      isFalse,
    );
  });

  test('a failed save preserves every draft field and permits retry', () async {
    await container.read(catEditorControllerProvider(null).future);
    final CatEditorController controller = container.read(
      catEditorControllerProvider(null).notifier,
    );
    final CatDraft draft = CatDraft.empty().copyWith(
      name: '  咕噜  ',
      breed: '英国短毛猫',
      birthday: DateTime(2024, 1, 1),
      adoptedAt: DateTime(2024, 2, 1),
      isNeutered: true,
      themeColorIndex: 4,
    );
    controller.replaceDraft(draft);
    service.failSave = true;
    expect(await controller.save(today: today), isNull);
    final CatEditorState failed = container
        .read(catEditorControllerProvider(null))
        .requireValue;
    expect(failed.draft, same(draft));
    expect(failed.saveError, isNotNull);
    expect(failed.isSaving, isFalse);
    service.failSave = false;
    expect((await controller.save(today: today))!.name, '咕噜');
  });

  test('future dates fail validation before calling the service', () async {
    await container.read(catEditorControllerProvider(null).future);
    final CatEditorController controller = container.read(
      catEditorControllerProvider(null).notifier,
    );
    controller.replaceDraft(
      CatDraft.empty().copyWith(
        name: '咕噜',
        birthday: today.add(const Duration(days: 1)),
      ),
    );
    expect(await controller.save(today: today), isNull);
    expect(service.createCalls, 0);
    final CatDraftValidationException error =
        container
                .read(catEditorControllerProvider(null))
                .requireValue
                .saveError!
            as CatDraftValidationException;
    expect(error.validation.errors['birthday'], isNotNull);
  });
}

class ControlledCatProfileService extends CatProfileService {
  ControlledCatProfileService(AppDatabase db)
    : super(CatRepository(db), RecordRepository(db), MemoryPhotoStore());

  int createCalls = 0;
  int updateCalls = 0;
  bool failSave = false;
  bool failDelete = false;
  Completer<Cat>? gate;

  @override
  Future<Cat> create(
    CatDraft draft, {
    required DateTime today,
    Map<String, int>? defaultIntervals,
  }) {
    createCalls++;
    if (failSave) return Future<Cat>.error(StateError('forced save failure'));
    return gate?.future ??
        super.create(draft, today: today, defaultIntervals: defaultIntervals);
  }

  @override
  Future<Cat> update(String catId, CatDraft draft, {required DateTime today}) {
    updateCalls++;
    if (failSave) return Future<Cat>.error(StateError('forced save failure'));
    return gate?.future ?? super.update(catId, draft, today: today);
  }

  @override
  Future<DeletedCatData> delete(String catId) {
    if (failDelete) {
      return Future<DeletedCatData>.error(StateError('forced delete failure'));
    }
    return super.delete(catId);
  }
}

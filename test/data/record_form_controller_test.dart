import 'dart:typed_data';

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/record_draft.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/photo/photo_store.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/services/record_form_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late String catId;
  final DateTime now = DateTime(2026, 9, 3, 12);

  setUp(() async {
    db = createTestDatabase();
    catId = (await CatRepository(db, now: () => now).create(name: '咕噜')).id;
  });

  tearDown(() => db.close());

  test('controller 更新草稿且照片最多保留 6 张', () async {
    final ProviderContainer container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        photoStoreProvider.overrideWithValue(TestPhotoStore()),
      ],
    );
    addTearDown(container.dispose);
    final RecordFormArgs args = RecordFormArgs(
      catId: catId,
      type: RecordType.diary,
      initialNow: now,
    );

    final RecordDraft initial = container.read(recordFormProvider(args));
    container.read(recordFormProvider(args).notifier).addPendingPhotos(<PendingPhoto>[
      for (int i = 0; i < 7; i++)
        PendingPhoto(sourceName: '$i.jpg', bytes: Uint8List.fromList(<int>[i])),
    ]);

    expect(initial.textValue, isNull);
    expect(container.read(recordFormProvider(args)).pendingPhotos, hasLength(6));
  });
}

class TestPhotoStore implements PhotoStore {
  @override
  Future<List<PendingPhoto>> pickGallery({required int maxCount}) async => <PendingPhoto>[];
  @override
  Future<PendingPhoto?> pickCamera() async => null;
  @override
  Future<Uint8List?> readBytes(String relativePath) async => null;
  @override
  Future<List<String>> commit(Iterable<PendingPhoto> photos) async => <String>[];
  @override
  Future<void> delete(String relativePath) async {}
  @override
  Future<void> deleteMany(Iterable<String> relativePaths) async {}
  @override
  Future<void> cleanOrphans(Set<String> referencedPaths) async {}
}

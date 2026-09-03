import 'dart:typed_data';

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/photo/photo_store.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/features/record/record_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late String catId;

  setUp(() async {
    db = createTestDatabase();
    catId = (await CatRepository(db).create(name: '测试猫')).id;
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          photoStoreProvider.overrideWithValue(_PhotoStore()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: RecordSheet(
              catId: catId,
              type: RecordType.diary,
              initialNow: DateTime(2026, 9, 3, 12),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('添加照片'));
    await tester.pump();
  }

  testWidgets('桌面平台不显示相机入口', (WidgetTester tester) async {
    await pump(tester);
    expect(find.text('相册'), findsOneWidget);
    expect(find.text('相机'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets(
    'Android 显示相机和相册入口',
    (WidgetTester tester) async {
      await pump(tester);
      expect(find.text('相册'), findsOneWidget);
      expect(find.text('相机'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}

class _PhotoStore implements PhotoStore {
  @override
  Future<List<PendingPhoto>> pickGallery({required int maxCount}) async =>
      <PendingPhoto>[];

  @override
  Future<PendingPhoto?> pickCamera() async => null;

  @override
  Future<Uint8List?> readBytes(String relativePath) async => null;

  @override
  Future<List<String>> commit(Iterable<PendingPhoto> photos) async =>
      <String>[];

  @override
  Future<void> delete(String relativePath) async {}

  @override
  Future<void> deleteMany(Iterable<String> relativePaths) async {}

  @override
  Future<void> cleanOrphans(Set<String> referencedPaths) async {}
}

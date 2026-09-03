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
  final DateTime now = DateTime(2026, 9, 3, 12);

  setUp(() async {
    db = createTestDatabase();
    catId = (await CatRepository(db, now: () => now).create(name: '咕噜')).id;
  });

  tearDown(() => db.close());

  Widget harness(RecordType type) => ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      photoStoreProvider.overrideWithValue(TestPhotoStore()),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: RecordSheet(catId: catId, type: type, initialNow: now),
      ),
    ),
  );

  testWidgets('弹窗显示类型标题、快捷日期和保存按钮', (tester) async {
    await tester.pumpWidget(harness(RecordType.weight));
    expect(find.text('体重'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);
    expect(find.text('昨天'), findsOneWidget);
    expect(find.bySemanticsLabel('保存'), findsAtLeastNWidgets(1));
  });

  testWidgets('日记默认展开心情与照片入口，备注可展开', (tester) async {
    await tester.pumpWidget(harness(RecordType.diary));
    expect(find.text('今天的心情'), findsOneWidget);
    expect(find.text('添加照片'), findsOneWidget);
    expect(find.text('添加备注'), findsOneWidget);
    await tester.tap(find.text('添加备注'));
    await tester.pump();
    expect(find.byType(TextField), findsWidgets);
  });

  testWidgets('自定义日期使用年月日滚筒', (tester) async {
    await tester.pumpWidget(harness(RecordType.weight));
    await tester.tap(find.text('自定义'));
    await tester.pump();
    expect(find.bySemanticsLabel('年份'), findsOneWidget);
    expect(find.bySemanticsLabel('月份'), findsOneWidget);
    expect(find.bySemanticsLabel('日期'), findsOneWidget);
  });
}

class TestPhotoStore implements PhotoStore {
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

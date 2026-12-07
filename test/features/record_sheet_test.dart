import 'dart:typed_data';

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/photo/photo_store.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/features/record/record_sheet.dart';
import 'package:cat_app/features/record/record_sheet_motion.dart';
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

  testWidgets('不支持照片的记录类型不显示照片入口', (tester) async {
    await tester.pumpWidget(harness(RecordType.weight));

    expect(find.text('添加照片'), findsNothing);
    expect(find.byIcon(Icons.photo_outlined), findsNothing);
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
    await tester.pump(const Duration(milliseconds: 650));
    expect(find.bySemanticsLabel('年份'), findsOneWidget);
    expect(find.bySemanticsLabel('月份'), findsOneWidget);
    expect(find.bySemanticsLabel('日期'), findsOneWidget);
  });

  testWidgets('同一录入壳切换记录类型时测量真实表单高度并弹性过渡', (tester) async {
    final ValueNotifier<RecordType> type = ValueNotifier(RecordType.bath);
    addTearDown(type.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          photoStoreProvider.overrideWithValue(TestPhotoStore()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<RecordType>(
              valueListenable: type,
              builder:
                  (BuildContext context, RecordType value, Widget? child) =>
                      RecordSheet(catId: catId, type: value, initialNow: now),
            ),
          ),
        ),
      ),
    );
    final Finder size = find.byType(RecordElasticSize).first;
    final double shortHeight = tester.getSize(size).height;
    type.value = RecordType.diary;
    await tester.pump();
    expect(tester.getSize(size).height, shortHeight);
    await tester.pump(const Duration(milliseconds: 100));
    final double movingHeight = tester.getSize(size).height;
    expect(movingHeight, greaterThan(shortHeight));
    await tester.pump(const Duration(milliseconds: 700));
    expect(tester.getSize(size).height, greaterThan(movingHeight));
    expect(find.text('今天的心情'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('编辑途中切换减弱动画保留输入框状态与草稿会话', (tester) async {
    final ValueNotifier<bool> reduce = ValueNotifier(false);
    addTearDown(reduce.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          photoStoreProvider.overrideWithValue(TestPhotoStore()),
        ],
        child: MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: reduce,
            builder: (BuildContext context, bool value, Widget? child) =>
                MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(disableAnimations: value),
                  child: child!,
                ),
            child: Scaffold(
              body: RecordSheet(
                catId: catId,
                type: RecordType.diary,
                initialNow: now,
              ),
            ),
          ),
        ),
      ),
    );
    const String story = '今天睡了一个长长的午觉';
    final Finder field = find.byWidgetPredicate(
      (Widget widget) =>
          widget is TextField && widget.decoration?.hintText == '写下今天的故事',
    );
    await tester.enterText(field, story);
    reduce.value = true;
    await tester.pump();
    expect(find.text(story), findsOneWidget);
    reduce.value = false;
    await tester.pump();
    expect(find.text(story), findsOneWidget);
    expect(tester.takeException(), isNull);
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

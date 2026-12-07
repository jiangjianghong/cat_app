import 'dart:async';
import 'dart:typed_data';

import 'package:cat_app/core/widgets/paw_toast.dart';
import 'package:cat_app/core/widgets/wheel_picker.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/record_draft.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/models/record_validation.dart';
import 'package:cat_app/data/models/tile_state.dart';
import 'package:cat_app/data/photo/photo_store.dart';
import 'package:cat_app/data/photo/photo_store_io.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/data/repositories/tile_repository.dart';
import 'package:cat_app/data/services/backup_service.dart';
import 'package:cat_app/data/services/record_form_controller.dart';
import 'package:cat_app/features/drawer/category_drawer.dart';
import 'package:cat_app/features/home/widgets/tile_content.dart';
import 'package:cat_app/features/home/widgets/weight_sparkline.dart';
import 'package:cat_app/features/record/forms/narrative_form.dart';
import 'package:cat_app/features/record/forms/numeric_form.dart';
import 'package:cat_app/features/record/record_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/photo_store_test.dart' show MemoryPhotoStore;
import '../helpers/test_db.dart';

void main() {
  test('computeTileState 防护 NaN、Infinity 与无效 intervalDays', () {
    final now = DateTime(2026, 12, 4, 10);
    final nanRecord = CatRecord(
      id: 'r1',
      catId: 'c1',
      type: RecordType.weight.storageKey,
      occurredAt: now.millisecondsSinceEpoch,
      numValue: double.nan,
      createdAt: now.millisecondsSinceEpoch,
      updatedAt: now.millisecondsSinceEpoch,
    );
    expect(
      computeTileState(
        type: RecordType.weight,
        records: [nanRecord],
        rule: null,
        now: now,
      ),
      isA<TileEmpty>(),
    );

    final bathRecord = CatRecord(
      id: 'r2',
      catId: 'c1',
      type: RecordType.bath.storageKey,
      occurredAt: now.millisecondsSinceEpoch,
      createdAt: now.millisecondsSinceEpoch,
      updatedAt: now.millisecondsSinceEpoch,
    );
    final invalidRule = ReminderRule(
      id: 'rule1',
      catId: 'c1',
      recordType: RecordType.bath.storageKey,
      intervalDays: 0,
      advanceDays: 0,
      enabled: true,
      createdAt: now.millisecondsSinceEpoch,
      updatedAt: now.millisecondsSinceEpoch,
    );
    expect(
      computeTileState(
        type: RecordType.bath,
        records: [bathRecord],
        rule: invalidRule,
        now: now,
      ),
      isA<TileElapsed>(),
    );

    final nanDraft = RecordDraft.initial(
      catId: 'c1',
      type: RecordType.weight,
      now: now,
    ).copyWith(numValue: double.nan);
    expect(validateRecordDraft(nanDraft, now).isValid, isFalse);
  });

  test('weightTrendPoints 同时间戳记录按创建时间与 ID 严格升序排列', () {
    const occurred = 1700000000000;
    // RecordRepository.watchRecent 返回降序：较新在前
    final newer = CatRecord(
      id: 'b',
      catId: 'c1',
      type: RecordType.weight.storageKey,
      occurredAt: occurred,
      numValue: 4.8,
      createdAt: occurred + 2000,
      updatedAt: occurred + 2000,
    );
    final older = CatRecord(
      id: 'a',
      catId: 'c1',
      type: RecordType.weight.storageKey,
      occurredAt: occurred,
      numValue: 4.2,
      createdAt: occurred + 1000,
      updatedAt: occurred + 1000,
    );
    final points = weightTrendPoints([newer, older]);
    expect(points.map((p) => p.value).toList(), [4.2, 4.8]);
  });

  test('BackupService.exportJson 自动跳过已软删猫咪的孤儿记录', () async {
    final db = createTestDatabase();
    addTearDown(db.close);
    final cats = CatRepository(db);
    final records = RecordRepository(db);
    final cat = await cats.create(name: '孤儿测试猫');
    await records.add(
      catId: cat.id,
      type: RecordType.weight,
      occurredAt: DateTime(2026, 12, 1),
      numValue: 4.5,
    );
    // 故意使用非级联软删制造孤儿行
    await cats.softDelete(cat.id);

    final backup = BackupService(db, MemoryPhotoStore());
    final json = await backup.exportJson();
    final summary = backup.inspectJson(json);
    expect(summary.catCount, 0);
    expect(summary.recordCount, 0);
  });

  test('RecordFormController 防护照片越界移除与并发 TileRepository.add', () async {
    final db = createTestDatabase();
    addTearDown(db.close);
    final cat = await CatRepository(db).create(name: '并发猫');
    final tiles = TileRepository(db);
    final results = await Future.wait([
      tiles.add(cat.id, RecordType.diary),
      tiles.add(cat.id, RecordType.diary),
    ]);
    expect(results.where((ok) => ok).length, 1);

    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    final args = RecordFormArgs(
      catId: cat.id,
      type: RecordType.diary,
      initialNow: DateTime(2026, 12, 4),
    );
    final controller = container.read(recordFormProvider(args).notifier);
    // 空列表与越界索引不应抛 RangeError
    controller.removePendingPhoto(-1);
    controller.removePendingPhoto(0);
    controller.removePendingPhoto(99);
    expect(container.read(recordFormProvider(args)).pendingPhotos, isEmpty);
  });

  testWidgets('WheelPicker 选项长度由 1 增至 30 时不触发 build 期异常或错误回写', (
    tester,
  ) async {
    List<String> values = ['1'];
    int selected = 0;
    final callbacks = <int>[];
    late StateSetter rebuild;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return WheelPicker(
                  values: values,
                  value: selected,
                  label: '日期',
                  onChanged: callbacks.add,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    rebuild(() {
      values = [for (int d = 1; d <= 30; d++) '$d'];
      selected = 29;
    });
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(callbacks, isEmpty);
  });

  testWidgets('NumericForm 边界整数约束小数范围，NarrativeForm 支持取消选中心情', (
    tester,
  ) async {
    final now = DateTime(2026, 12, 4);
    final weightDraft = RecordDraft.initial(
      catId: 'c1',
      type: RecordType.weight,
      now: now,
    ).copyWith(numValue: 15.0);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: NumericForm(draft: weightDraft, onChanged: (_) {}),
          ),
        ),
      ),
    );
    await tester.pump();
    final pickers = tester
        .widgetList<WheelPicker>(find.byType(WheelPicker))
        .toList();
    // 15.0 kg 时小数滚轮仅允许 '0'，不能滚出 15.1–15.9
    expect(pickers[1].values, ['0']);

    RecordDraft diary = RecordDraft.initial(
      catId: 'c1',
      type: RecordType.diary,
      now: now,
    ).copyWith(extra: const {'mood': 'happy'});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => NarrativeForm(
              draft: diary,
              onChanged: (next) => setState(() => diary = next),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.widgetWithText(ChoiceChip, '开心'));
    await tester.pump();
    expect(diary.mood, isNull);
  });

  testWidgets('RecordSheet 校验失败通过弹层内联展示可见错误', (tester) async {
    final db = createTestDatabase();
    addTearDown(db.close);
    final cat = await CatRepository(db).create(name: '校验猫');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          photoStoreProvider.overrideWithValue(MemoryPhotoStore()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showRecordSheet(
                  context,
                  catId: cat.id,
                  type: RecordType.diary,
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text('保存'));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('record-sheet-error')), findsOneWidget);
    expect(find.text('请填写心情、正文或添加照片'), findsOneWidget);
  });

  testWidgets('CategoryDrawer 极小视口与大字体下不抛异常也不溢出', (tester) async {
    final db = createTestDatabase();
    addTearDown(db.close);
    final cat = await CatRepository(db).create(name: '矮窗猫');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 48,
              width: 320,
              child: CategoryDrawer(catId: cat.id, onOpenRecord: (_) {}),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.drag(find.byType(CategoryDrawer), const Offset(0, -20));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('TileContent 窄小体重磁贴在 3x 大字体下不溢出', (tester) async {
    final now = DateTime(2026, 12, 4);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(3),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: SizedBox(
            width: 150,
            height: 80,
            child: TileContent(
              type: RecordType.weight,
              state: TileValue(value: 4.5, unit: 'kg', occurredAt: now),
              accent: Colors.orange,
              weightTrend: [
                WeightTrendPoint(
                  occurredAt: now.millisecondsSinceEpoch - 86400000,
                  value: 4.2,
                ),
                WeightTrendPoint(
                  occurredAt: now.millisecondsSinceEpoch,
                  value: 4.5,
                ),
              ],
              reserveHistorySpace: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('4.5'), findsOneWidget);
  });

  testWidgets('PawToast 在宿主路由切换失活时安全关闭不抛 build 期异常', (tester) async {
    late BuildContext homeContext;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            homeContext = context;
            return const Scaffold(body: Text('首页'));
          },
        ),
      ),
    );
    final handle = showPawToast(homeContext, '测试提示');
    await tester.pump();
    unawaited(
      Navigator.of(homeContext).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('下一页')),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    handle.close();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  test('LocalPhotoStore 空 commit 不触碰文件系统且 pickGallery(maxCount: 0) 安全返回', () async {
    var docCalls = 0;
    final store = LocalPhotoStore(
      documentsDirectory: () async {
        docCalls++;
        throw StateError('should not touch filesystem');
      },
    );
    expect(await store.commit(const <PendingPhoto>[]), isEmpty);
    expect(docCalls, 0);
    expect(await store.pickGallery(maxCount: 0), isEmpty);
    expect(
      PendingPhoto(sourceName: 'a.jpg', bytes: Uint8List(0)).bytes,
      isEmpty,
    );
  });
}

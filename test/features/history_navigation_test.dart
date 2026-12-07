import 'dart:async';

import 'package:cat_app/app/app.dart';
import 'package:cat_app/app/app_router.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/features/cat/cat_profile_providers.dart';
import 'package:cat_app/features/cat/widgets/record_timeline.dart';
import 'package:cat_app/features/detail/record_detail_sheet.dart';
import 'package:cat_app/features/detail/record_type_detail_provider.dart';
import 'package:cat_app/features/record/record_sheet.dart';
import 'package:cat_app/features/reminders/reminder_providers.dart';
import 'package:cat_app/features/settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';
import '../helpers/app_preferences.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late Cat cat;
  final now = DateTime(2026, 9, 8, 12);

  setUp(() async {
    db = createTestDatabase();
    cat = await CatRepository(db).create(name: '档案测试猫', breed: '中华田园猫');
    final repository = RecordRepository(db);
    for (var i = 0; i < 45; i++) {
      await repository.add(
        catId: cat.id,
        type: RecordType.bath,
        occurredAt: now.subtract(Duration(days: i)),
      );
    }
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        databaseProvider.overrideWithValue(db),
        historyNowProvider.overrideWithValue(now),
        reminderClockProvider.overrideWithValue(now),
        appSettingsRepositoryProvider.overrideWithValue(
          MemoryAppSettingsRepository(),
        ),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> mount(WidgetTester tester, String route) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const CatApp()),
    );
    container.read(routerProvider).go(route);
    await flush(tester);
    addTearDown(() async {
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }

  testWidgets('无效路由可返回首页，缺失猫咪显示可恢复状态', (tester) async {
    await mount(tester, '/cats/${cat.id}/records/unknown-type');
    expect(find.byType(RouteProblemPage), findsOneWidget);
    await tester.tap(find.text('返回首页'));
    await flush(tester);
    expect(find.text('档案测试猫'), findsWidgets);
    container.read(routerProvider).go('/cats/missing');
    await flush(tester);
    expect(find.text('找不到这只猫咪'), findsOneWidget);
    expect(find.text('返回首页'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('档案显示真实资料、范围与时间线，记录点击打开详情并支持编辑与删除入口', (tester) async {
    await tester.runAsync(
      () => RecordRepository(db).add(
        catId: cat.id,
        type: RecordType.diary,
        occurredAt: now,
        textValue: '今天在窗边晒太阳',
        extra: {'mood': 'happy', 'note': '完整备注内容'},
      ),
    );
    await mount(tester, '/cats/${cat.id}');
    expect(find.text('档案测试猫'), findsOneWidget);
    expect(find.text('中华田园猫'), findsOneWidget);
    expect(find.text('记录第一次体重'), findsOneWidget);
    expect(find.textContaining('生日 ·'), findsNothing);
    expect(find.textContaining('来到家里 ·'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('今天在窗边晒太阳'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byType(RecordTimeline), findsOneWidget);
    await tester.tap(find.text('今天在窗边晒太阳'));
    await flush(tester);
    expect(find.text('备注'), findsOneWidget);
    expect(find.text('完整备注内容'), findsWidgets);
    expect(find.text('编辑记录'), findsOneWidget);
    expect(find.text('删除记录'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('16种记录可按稳定URL进入详情且新增使用正确类型', (tester) async {
    await mount(tester, '/cats/${cat.id}/records/weight');
    for (final type in RecordType.values) {
      container
          .read(routerProvider)
          .go('/cats/${cat.id}/records/${type.storageKey}');
      await flush(tester);
      expect(find.text('${type.label}历史'), findsOneWidget);
      expect(find.text('新增记录'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: type.storageKey);
    }
    await tester.tap(find.text('新增记录'));
    await flush(tester);
    expect(find.byType(RecordSheet), findsOneWidget);
    expect(
      tester.widget<RecordSheet>(find.byType(RecordSheet)).type,
      RecordType.diary,
    );
  });

  testWidgets('历史窗口扩大后完整展示记录且没有重复', (tester) async {
    await mount(tester, '/cats/${cat.id}/records/bath');
    final key = (catId: cat.id, type: RecordType.bath);
    expect(
      container.read(recordTypeHistoryProvider(key)).requireValue.records,
      hasLength(40),
    );
    container.read(recordTypeHistoryLimitProvider(key).notifier).loadMore();
    await flush(tester);
    expect(
      container.read(recordTypeHistoryProvider(key)).requireValue.records,
      hasLength(45),
    );
    final window = container.read(recordTypeHistoryProvider(key)).requireValue;
    expect(window.records, hasLength(45));
    expect(window.records.map((r) => r.recordId).toSet(), hasLength(45));
    expect(tester.takeException(), isNull);
  });

  testWidgets('损坏JSON的详情仍能读取正文和局部损坏照片', (tester) async {
    final row = await tester.runAsync(
      () => RecordRepository(db).add(
        catId: cat.id,
        type: RecordType.diary,
        occurredAt: now,
        textValue: '完整正文',
        photoPaths: ['photos/missing.jpg'],
      ),
    );
    await mount(tester, '/cats/${cat.id}/records/diary');
    final record = container
        .read(
          recordTypeHistoryProvider((catId: cat.id, type: RecordType.diary)),
        )
        .requireValue
        .records
        .single;
    expect(record.recordId, row!.id);
    unawaited(
      showRecordDetailSheet(
        tester.element(find.byType(Scaffold).last),
        record: record,
      ),
    );
    await flush(tester);
    expect(find.text('完整正文'), findsWidgets);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is SelectableText && widget.data == '完整正文',
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.broken_image_outlined), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:cat_app/app/app.dart';
import 'package:cat_app/app/app_router.dart';
import 'package:cat_app/core/theme/app_theme.dart';
import 'package:cat_app/core/utils/date_x.dart';
import 'package:cat_app/core/utils/haptics.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/history_range.dart';
import 'package:cat_app/data/models/record_draft.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/photo/photo_store.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/data/repositories/reminder_repository.dart';
import 'package:cat_app/data/services/record_submission_service.dart';
import 'package:cat_app/features/cat/cat_profile_providers.dart';
import 'package:cat_app/features/detail/record_type_detail_page.dart';
import 'package:cat_app/features/record/forms/narrative_form.dart';
import 'package:cat_app/features/record/forms/numeric_form.dart';
import 'package:cat_app/features/record/record_sheet.dart';
import 'package:cat_app/features/reminders/reminder_providers.dart';
import 'package:cat_app/features/settings/app_settings.dart';
import 'package:cat_app/features/settings/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;

import '../data/photo_store_test.dart' show MemoryPhotoStore;
import '../helpers/app_preferences.dart';
import '../helpers/test_db.dart';

Uint8List _samplePng() =>
    Uint8List.fromList(img.encodePng(img.Image(width: 8, height: 8)));

void main() {
  group('日期与年龄展示优化', () {
    test('formatCatAge 正确处理幼猫天数、月龄、整岁与未来日期', () {
      final DateTime now = DateTime(2026, 12, 7);
      expect(formatCatAge(DateTime(2026, 12, 7), now), '今天出生');
      expect(formatCatAge(DateTime(2026, 11, 20), now), '17 天');
      expect(formatCatAge(DateTime(2026, 9, 7), now), '3 个月');
      expect(formatCatAge(DateTime(2024, 12, 7), now), '2 岁');
      expect(formatCatAge(DateTime(2024, 9, 7), now), '2 岁 3 个月');
      expect(formatCatAge(DateTime(2026, 12, 8), now), '生日尚未到来');
    });

    test('formatCompanionshipDays 包含到家当天并忽略未来领养日', () {
      final DateTime now = DateTime(2026, 12, 7);
      expect(formatCompanionshipDays(DateTime(2026, 12, 7), now), '相伴 1 天');
      expect(formatCompanionshipDays(DateTime(2026, 11, 7), now), '相伴 31 天');
      expect(formatCompanionshipDays(DateTime(2026, 12, 8), now), isNull);
    });
  });

  group('扩展设置与周期模板持久化', () {
    test('AppSettings 正确序列化触觉、默认范围与自定义周期并过滤非法项', () {
      const AppSettings original = AppSettings(
        themeMode: ThemeMode.dark,
        hapticsEnabled: false,
        defaultHistoryRange: HistoryRange.days30,
        defaultIntervals: <String, int>{
          'dewormExternal': 45,
          'nailTrim': 21,
        },
      );
      final Map<String, Object> encoded = original.toJson();
      final AppSettings restored = AppSettings.fromJson(
        jsonDecode(jsonEncode(encoded)) as Map<String, dynamic>,
      );
      expect(restored, original);
      expect(restored.defaultIntervalFor(RecordType.dewormExternal), 45);
      expect(restored.defaultIntervalFor(RecordType.dewormInternal), 90);

      final AppSettings sanitized = AppSettings.fromJson(<String, dynamic>{
        'hapticsEnabled': 'nope',
        'defaultHistoryRange': 'invalid',
        'defaultIntervals': <String, dynamic>{
          'dewormExternal': 45,
          'weight': 10, // 数值型不合法
          'bath': 0, // 小于 1 不合法
          'unknown': 30,
        },
      });
      expect(sanitized.hapticsEnabled, isTrue);
      expect(sanitized.defaultHistoryRange, HistoryRange.days90);
      expect(sanitized.defaultIntervals, const <String, int>{
        'dewormExternal': 45,
      });
    });

    test('新建猫咪套用自定义默认周期，批量同步保留原有提醒开关状态', () async {
      final AppDatabase db = createTestDatabase();
      addTearDown(db.close);
      final CatRepository cats = CatRepository(db);
      final ReminderRepository reminders = ReminderRepository(db);

      final Cat first = await cats.create(
        name: '橘座',
        defaultIntervals: const <String, int>{'dewormExternal': 45},
      );
      final Cat second = await cats.create(name: '奶牛');

      final ReminderRule? firstExternal = await reminders
          .watchRule(first.id, RecordType.dewormExternal)
          .first;
      expect(firstExternal!.intervalDays, 45);
      expect(firstExternal.enabled, isTrue);

      // 给第一只猫主动开启洗澡提醒，给第二只猫保持关闭
      await reminders.upsert(
        catId: first.id,
        type: RecordType.bath,
        intervalDays: 30,
        advanceDays: 5,
        enabled: true,
      );

      final int synced = await reminders.applyDefaultIntervalsToAllCats(
        const <RecordType, int>{
          RecordType.dewormExternal: 60,
          RecordType.bath: 3, // 新周期 3 天小于原提前 5 天，应自动钳制到 3
        },
      );
      expect(synced, 2);

      final ReminderRule? firstBath = await reminders
          .watchRule(first.id, RecordType.bath)
          .first;
      final ReminderRule? secondBath = await reminders
          .watchRule(second.id, RecordType.bath)
          .first;
      final ReminderRule? secondExternal = await reminders
          .watchRule(second.id, RecordType.dewormExternal)
          .first;
      expect(firstBath!.intervalDays, 3);
      expect(firstBath.advanceDays, 3);
      expect(firstBath.enabled, isTrue, reason: '保留用户已开启状态');
      expect(secondBath!.intervalDays, 3);
      expect(secondBath.enabled, isFalse, reason: '保留未开启状态');
      expect(secondExternal!.intervalDays, 60);
    });

    test('SystemHaptics 在禁用时不调用系统震动', () async {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(hapticsEnabledProvider.notifier).setEnabled(false);
      await container.read(hapticsProvider).selectionClick();
      expect(container.read(hapticsEnabledProvider), isFalse);
    });
  });

  group('记录编辑与删除数据闭环', () {
    test('编辑记录更新字段并清理移除的旧照片，同时保留未知 extraJson 键', () async {
      final AppDatabase db = createTestDatabase();
      addTearDown(db.close);
      final MemoryPhotoStore photos = MemoryPhotoStore();
      final CatRepository cats = CatRepository(db);
      final RecordRepository records = RecordRepository(db);
      final RecordSubmissionService service = RecordSubmissionService(
        records,
        photos,
      );
      final Cat cat = await cats.create(name: '花花');
      final List<String> initialPhotos = await photos.commit(<PendingPhoto>[
        PendingPhoto(sourceName: 'a.jpg', bytes: _samplePng()),
        PendingPhoto(sourceName: 'b.jpg', bytes: _samplePng()),
      ]);
      final CatRecord created = await records.add(
        catId: cat.id,
        type: RecordType.diary,
        occurredAt: DateTime(2026, 12, 1, 9, 0),
        textValue: '原正文',
        extra: <String, Object?>{
          'mood': 'happy',
          'note': '原备注',
          'legacyField': 'keep-me',
        },
        photoPaths: initialPhotos,
      );

      final RecordDraft draft = RecordDraft.fromRecord(created).copyWith(
        textValue: '修改后的正文',
        note: '修改后的备注',
        existingPhotoPaths: <String>[initialPhotos.first],
        pendingPhotos: <PendingPhoto>[
          PendingPhoto(sourceName: 'c.jpg', bytes: _samplePng()),
        ],
      );
      final CatRecord updated = await service.submit(draft);
      expect(updated.id, created.id);
      expect(updated.textValue, '修改后的正文');
      final Map<String, dynamic> extra =
          jsonDecode(updated.extraJson!) as Map<String, dynamic>;
      expect(extra['note'], '修改后的备注');
      expect(extra['legacyField'], 'keep-me');
      final List<dynamic> storedPhotos =
          jsonDecode(updated.photoPaths!) as List<dynamic>;
      expect(storedPhotos, hasLength(2));
      expect(storedPhotos.first, initialPhotos.first);
      expect(photos.files.containsKey(initialPhotos.last), isFalse);

      await service.delete(updated.id);
      expect(await records.getById(updated.id), isNull);
      for (final Object? path in storedPhotos) {
        expect(photos.files.containsKey(path), isFalse);
      }
    });
  });

  group('UI 优化与扩展交互', () {
    testWidgets('NumericForm 支持 +/- 微调和一键沿用上次数值', (tester) async {
      RecordDraft draft = RecordDraft.initial(
        catId: 'c1',
        type: RecordType.weight,
        now: DateTime(2026, 12, 7),
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (BuildContext context, StateSetter setState) =>
                    NumericForm(
                      draft: draft,
                      lastValue: 6.4,
                      onChanged: (RecordDraft next) =>
                          setState(() => draft = next),
                    ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey<String>('numeric-use-last')));
      await tester.pump();
      expect(draft.numValue, closeTo(6.4, 0.001));

      await tester.tap(find.byKey(const ValueKey<String>('numeric-step-up')));
      await tester.pump();
      expect(draft.numValue, closeTo(6.5, 0.001));

      await tester.tap(find.byKey(const ValueKey<String>('numeric-step-down')));
      await tester.pump();
      expect(draft.numValue, closeTo(6.4, 0.001));
    });

    testWidgets('NarrativeForm 正确回显已有日记正文', (tester) async {
      final RecordDraft draft = RecordDraft.initial(
        catId: 'c1',
        type: RecordType.diary,
        now: DateTime(2026, 12, 7),
      ).copyWith(textValue: '已保存的日记正文');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NarrativeForm(draft: draft, onChanged: (_) {}),
          ),
        ),
      );
      expect(find.text('已保存的日记正文'), findsOneWidget);
    });

    testWidgets('体外驱虫详情页展示周期卡片并支持原地调整外驱间隔时间与多猫同步', (tester) async {
      final AppDatabase db = createTestDatabase();
      addTearDown(db.close);
      final DateTime now = DateTime(2026, 12, 7, 10);
      final CatRepository cats = CatRepository(db, now: () => now);
      final RecordRepository records = RecordRepository(db, now: () => now);
      final Cat catA = await cats.create(name: '大橘');
      final Cat catB = await cats.create(name: '三花');
      await records.add(
        catId: catA.id,
        type: RecordType.dewormExternal,
        occurredAt: DateTime(2026, 12, 1),
        textValue: '博来恩',
      );
      final ProviderContainer container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          databaseProvider.overrideWithValue(db),
          localDayProvider.overrideWithValue(DateTime(2026, 12, 7)),
          historyNowProvider.overrideWithValue(now),
          reminderClockProvider.overrideWithValue(now),
          appSettingsRepositoryProvider.overrideWithValue(
            MemoryAppSettingsRepository(),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildAppTheme(
              brightness: Brightness.light,
              accent: Colors.orange,
            ),
            home: RecordTypeDetailPage(
              catId: catA.id,
              type: RecordType.dewormExternal,
            ),
          ),
        ),
      );
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(
        find.byKey(const ValueKey<String>('detail-reminder-card')),
        findsOneWidget,
      );
      expect(find.textContaining('每 30 天'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('detail-edit-reminder')),
      );
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // 点 45 天快捷预设 + 实时预览 + 同步应用到全部猫咪
      await tester.tap(
        find.byKey(const ValueKey<String>('reminder-interval-preset-45')),
      );
      await tester.pump();
      expect(find.textContaining('2027/1/15'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('reminder-apply-all-cats')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('reminder-apply-all-cats')),
      );
      await tester.pump();

      await tester.ensureVisible(find.text('保存提醒'));
      await tester.tap(find.text('保存提醒'));
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.textContaining('每 45 天'), findsOneWidget);
      final ReminderRule? ruleB = await tester.runAsync<ReminderRule?>(
        () => ReminderRepository(
          db,
        ).watchRule(catB.id, RecordType.dewormExternal).first,
      );
      expect(ruleB!.intervalDays, 45);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('档案页支持搜索筛选、详情页编辑与删除记录完整流转', (tester) async {
      final AppDatabase db = createTestDatabase();
      addTearDown(db.close);
      final DateTime now = DateTime(2026, 12, 7, 10);
      final Cat cat = await CatRepository(db, now: () => now).create(
        name: '小煤球',
        adoptedAt: DateTime(2026, 11, 7),
      );
      final RecordRepository records = RecordRepository(db, now: () => now);
      await records.add(
        catId: cat.id,
        type: RecordType.dewormExternal,
        occurredAt: DateTime(2026, 12, 5, 10),
        textValue: '大宠爱',
      );
      await records.add(
        catId: cat.id,
        type: RecordType.diary,
        occurredAt: DateTime(2026, 12, 6, 14),
        textValue: '窗台晒太阳',
        extra: <String, Object?>{'mood': 'happy', 'note': '很乖'},
      );

      final ProviderContainer container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          databaseProvider.overrideWithValue(db),
          photoStoreProvider.overrideWithValue(MemoryPhotoStore()),
          localDayProvider.overrideWithValue(DateTime(2026, 12, 7)),
          historyNowProvider.overrideWithValue(now),
          reminderClockProvider.overrideWithValue(now),
          appSettingsRepositoryProvider.overrideWithValue(
            MemoryAppSettingsRepository(),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const CatApp(),
        ),
      );
      container.read(routerProvider).go('/cats/${cat.id}');
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }

      expect(find.text('相伴 31 天'), findsOneWidget);

      // 按关键词搜索
      final Finder search = find.byKey(
        const ValueKey<String>('profile-timeline-search'),
      );
      await tester.ensureVisible(search);
      await tester.enterText(search, '大宠爱');
      await tester.pump();
      expect(find.text('大宠爱'), findsWidgets);
      expect(find.text('窗台晒太阳'), findsNothing);

      // 清除搜索后点日记编辑并修改正文
      final Finder clearSearch = find.byTooltip('清除搜索');
      await tester.ensureVisible(clearSearch);
      await tester.pump();
      await tester.tap(clearSearch);
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('窗台晒太阳'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('窗台晒太阳'));
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      await tester.tap(find.byKey(const ValueKey<String>('record-detail-edit')));
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(RecordSheet), findsOneWidget);
      expect(find.text('编辑日记'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(RecordSheet),
          matching: find.text('窗台晒太阳'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(RecordSheet),
          matching: find.text('很乖'),
        ),
        findsOneWidget,
      );

      final Finder diaryField = find.byWidgetPredicate(
        (Widget w) => w is TextField && w.decoration?.hintText == '写下今天的故事',
      );
      await tester.enterText(diaryField, '更新后的日记正文');
      await tester.tap(find.text('保存修改'));
      for (int i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('更新后的日记正文'), findsOneWidget);

      // 再次打开并删除记录
      await tester.tap(find.text('更新后的日记正文'));
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(
        find.byKey(const ValueKey<String>('record-detail-delete')),
      );
      await tester.pump();
      await tester.tap(find.text('确认删除'));
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('更新后的日记正文'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('设置页可切换触觉、默认范围并配置外驱默认周期模板', (tester) async {
      final MemoryAppSettingsRepository settingsRepo =
          MemoryAppSettingsRepository();
      final ProviderContainer container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          appSettingsRepositoryProvider.overrideWithValue(settingsRepo),
        ],
      );
      addTearDown(container.dispose);
      final GoRouter router = GoRouter(
        initialLocation: '/settings',
        routes: <RouteBase>[
          GoRoute(path: '/settings', builder: (_, _) => const SettingsPage()),
          GoRoute(path: '/', builder: (_, _) => const SizedBox.shrink()),
          GoRoute(path: '/reminders', builder: (_, _) => const SizedBox.shrink()),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            theme: buildAppTheme(
              brightness: Brightness.light,
              accent: Colors.orange,
            ),
          ),
        ),
      );
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // 关闭触觉反馈
      final Finder haptics = find.byKey(
        const ValueKey<String>('settings-haptics'),
      );
      await tester.scrollUntilVisible(
        haptics,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(haptics);
      await tester.pump();
      expect(settingsRepo.value.hapticsEnabled, isFalse);

      // 打开默认周期模板并修改体外驱虫默认间隔为 45 天
      final Finder templateEntry = find.byKey(
        const ValueKey<String>('settings-default-intervals'),
      );
      await tester.scrollUntilVisible(
        templateEntry,
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(templateEntry);
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final Finder externalTile = find.byKey(
        const ValueKey<String>('default-interval-dewormExternal'),
      );
      await tester.ensureVisible(externalTile);
      await tester.tap(externalTile);
      for (int i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      await tester.tap(find.widgetWithText(ChoiceChip, '45 天'));
      await tester.pump();
      await tester.tap(find.text('确定'));
      for (int i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(settingsRepo.value.defaultIntervals['dewormExternal'], 45);
      expect(find.text('每 45 天'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}

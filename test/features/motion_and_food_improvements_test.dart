import 'dart:convert';
import 'dart:typed_data';

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/record_draft.dart';
import 'package:cat_app/data/models/record_presentation.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/models/record_validation.dart';
import 'package:cat_app/data/models/tile_state.dart';
import 'package:cat_app/data/photo/photo_store.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/features/drawer/category_drawer.dart';
import 'package:cat_app/features/home/widgets/tile_content.dart';
import 'package:cat_app/features/home/widgets/weight_sparkline.dart';
import 'package:cat_app/features/record/record_sheet.dart';
import 'package:cat_app/features/settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

class _NoopPhotoStore implements PhotoStore {
  @override
  Future<List<String>> commit(Iterable<PendingPhoto> photos) async =>
      const <String>[];

  @override
  Future<void> delete(String relativePath) async {}

  @override
  Future<void> deleteMany(Iterable<String> relativePaths) async {}

  @override
  Future<void> cleanOrphans(Set<String> referencedPaths) async {}

  @override
  Future<PendingPhoto?> pickCamera() async => null;

  @override
  Future<List<PendingPhoto>> pickGallery({required int maxCount}) async =>
      const <PendingPhoto>[];

  @override
  Future<Uint8List?> readBytes(String relativePath) async => null;
}

class _MemorySettingsRepo implements AppSettingsRepository {
  _MemorySettingsRepo([this._value = const AppSettings()]);

  AppSettings _value;

  @override
  Future<AppSettings> load() async => _value;

  @override
  Future<void> save(AppSettings settings) async {
    _value = settings;
  }
}

void main() {
  group('双列体重磁贴曲线宽度', () {
    final DateTime now = DateTime(2026, 12, 7, 10, 0);
    final List<WeightTrendPoint> trend = <WeightTrendPoint>[
      WeightTrendPoint(
        occurredAt: now.subtract(const Duration(days: 20)).millisecondsSinceEpoch,
        value: 3.9,
      ),
      WeightTrendPoint(
        occurredAt: now.subtract(const Duration(days: 10)).millisecondsSinceEpoch,
        value: 4.1,
      ),
      WeightTrendPoint(occurredAt: now.millisecondsSinceEpoch, value: 4.3),
    ];

    testWidgets('双列体重磁贴的曲线宽度明显大于旧版 96px 上限', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 112,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: TileContent(
                  type: RecordType.weight,
                  isWide: true,
                  accent: const Color(0xFFE8A87C),
                  state: TileValue(
                    value: 4.3,
                    unit: 'kg',
                    occurredAt: now,
                    delta: 0.2,
                  ),
                  weightTrend: trend,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      final Size chartSize = tester.getSize(find.byType(WeightSparkline));
      expect(
        chartSize.width,
        greaterThan(150),
        reason: '双列体重磁贴曲线应充分利用右侧空间而非被锁死在 96px',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('大字体 3x 下双列体重磁贴与曲线不溢出', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(3)),
            child: Scaffold(
              body: SizedBox(
                width: 320,
                height: 112,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: TileContent(
                    type: RecordType.weight,
                    isWide: true,
                    accent: const Color(0xFFE8A87C),
                    state: TileValue(
                      value: 4.3,
                      unit: 'kg',
                      occurredAt: now,
                      delta: 0.2,
                    ),
                    weightTrend: trend,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(WeightSparkline), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('底部添加记录抽屉缓动曲线', () {
    late AppDatabase db;
    late String catId;

    setUp(() async {
      db = createTestDatabase();
      catId = (await CatRepository(db).create(name: '团子')).id;
    });

    tearDown(() => db.close());

    testWidgets('点击添加记录以柔和 S 曲线展开，前期不瞬间跳完，末期平滑落位', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            home: Scaffold(
              body: CategoryDrawer(catId: catId, onOpenRecord: (_) {}),
            ),
          ),
        ),
      );
      await tester.pump();
      final Finder panel = find.byKey(
        const ValueKey<String>('category-drawer-panel'),
      );
      final double collapsed = tester.getSize(panel).height;
      final double target = tester.getSize(find.byType(Scaffold)).height * 0.52;

      await tester.tap(find.text('添加记录').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final double early = tester.getSize(panel).height;
      final double earlyFraction = (early - collapsed) / (target - collapsed);
      expect(earlyFraction, greaterThan(0));
      expect(
        earlyFraction,
        lessThan(0.25),
        reason: 'S 曲线前期应轻柔起步，不应像高刚度弹簧那样瞬间跳出过半',
      );

      await tester.pump(const Duration(milliseconds: 160));
      final double mid = tester.getSize(panel).height;
      expect(mid, greaterThan(early));
      expect(mid, lessThan(target));

      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.getSize(panel).height, closeTo(target, 0.5));
      expect(tester.takeException(), isNull);
    });
  });

  group('添粮 / 换粮与常用品牌', () {
    final DateTime now = DateTime(2026, 12, 7, 10, 0);

    test('AppSettings 持久化并规范化常用猫粮品牌且兼容旧 JSON', () {
      final AppSettings legacy = AppSettings.fromJson(<String, dynamic>{
        'version': 1,
        'themeMode': 'dark',
      });
      expect(legacy.favoriteFoodBrands, isEmpty);

      final AppSettings parsed = AppSettings.fromJson(<String, dynamic>{
        'version': 1,
        'favoriteFoodBrands': <Object?>['  渴望  ', '', '皇家', '渴望', 123],
      });
      expect(parsed.favoriteFoodBrands, <String>['渴望', '皇家']);

      final Map<String, Object> serialized = parsed.toJson();
      expect(serialized['favoriteFoodBrands'], <String>['渴望', '皇家']);
    });

    test('RecordPresentation 正确展示添粮/换粮、品牌与重量，并兼容旧换粮记录', () {
      CatRecord makeRecord({String? textValue, Map<String, Object?>? extra}) =>
          CatRecord(
            id: 'r1',
            catId: 'c1',
            type: RecordType.foodChange.storageKey,
            occurredAt: now.millisecondsSinceEpoch,
            textValue: textValue,
            extraJson: extra == null ? null : jsonEncode(extra),
            createdAt: now.millisecondsSinceEpoch,
            updatedAt: now.millisecondsSinceEpoch,
          );

      final RecordPresentation legacy = RecordPresentation.fromRecord(
        makeRecord(textValue: '皇家'),
      )!;
      expect(legacy.primarySummary, '皇家');
      expect(legacy.details, <String, String>{'粮食品牌': '皇家'});

      final RecordPresentation refill = RecordPresentation.fromRecord(
        makeRecord(
          textValue: '渴望',
          extra: <String, Object?>{
            'foodAction': 'refill',
            'foodWeight': 100,
            'foodWeightUnit': 'g',
          },
        ),
      )!;
      expect(refill.primarySummary, '添粮 · 渴望 · 100 g');
      expect(refill.details, <String, String>{
        '操作': '添粮',
        '粮食品牌': '渴望',
        '重量': '100 g',
      });

      final RecordPresentation switched = RecordPresentation.fromRecord(
        makeRecord(
          textValue: '百利',
          extra: <String, Object?>{
            'foodAction': 'switch',
            'foodWeight': 1.5,
            'foodWeightUnit': 'kg',
          },
        ),
      )!;
      expect(switched.primarySummary, '换粮 · 百利 · 1.5 kg');
      expect(switched.details['操作'], '换粮');
      expect(switched.details['重量'], '1.5 kg');
    });

    test('validateRecordDraft 校验粮食重量正数与合法性', () {
      final RecordDraft base = RecordDraft.initial(
        catId: 'c1',
        type: RecordType.foodChange,
        now: now,
      );
      expect(validateRecordDraft(base, now).isValid, isTrue);

      final RecordDraft zeroWeight = base.copyWith(
        extra: <String, Object?>{...base.extra, 'foodWeight': 0},
      );
      expect(validateRecordDraft(zeroWeight, now).errors['foodWeight'], isNotNull);

      final RecordDraft invalidText = base.copyWith(
        extra: <String, Object?>{...base.extra, 'foodWeightInvalid': true},
      );
      expect(validateRecordDraft(invalidText, now).errors['foodWeight'], isNotNull);

      final RecordDraft validWeight = base.copyWith(
        textValue: '渴望',
        extra: <String, Object?>{
          ...base.extra,
          'foodWeight': 200,
          'foodWeightUnit': 'g',
        },
      );
      expect(validateRecordDraft(validWeight, now).isValid, isTrue);
    });

    testWidgets('添粮/换粮表单支持添加与移除常用品牌、填写重量、保存及编辑还原', (
      WidgetTester tester,
    ) async {
      final AppDatabase db = createTestDatabase();
      addTearDown(db.close);
      final String catId = (await tester.runAsync(
        () => CatRepository(db, now: () => now).create(name: '年糕'),
      ))!.id;
      final _MemorySettingsRepo settingsRepo = _MemorySettingsRepo(
        const AppSettings(favoriteFoodBrands: <String>['皇家']),
      );

      final ProviderContainer container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          photoStoreProvider.overrideWithValue(_NoopPhotoStore()),
          appSettingsRepositoryProvider.overrideWithValue(settingsRepo),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: RecordSheet(
                catId: catId,
                type: RecordType.foodChange,
                initialNow: now,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 默认存在「添粮」「换粮」和已有常用品牌「皇家」
      expect(find.text('添粮'), findsOneWidget);
      expect(find.text('换粮'), findsOneWidget);
      expect(find.text('常用品牌'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('favorite-brand-皇家')), findsOneWidget);

      // 输入尚未使用过的品牌「渴望」，应显示「添加到常用品牌」按钮
      await tester.enterText(
        find.byKey(const ValueKey<String>('food-brand-field')),
        '渴望',
      );
      await tester.pumpAndSettle();
      final Finder addFavBtn = find.byKey(
        const ValueKey<String>('add-favorite-brand'),
      );
      expect(addFavBtn, findsOneWidget);

      // 点击添加到常用品牌后持久化并展示在常用品牌区，同时按钮消失
      await tester.ensureVisible(addFavBtn);
      await tester.pumpAndSettle();
      await tester.tap(addFavBtn);
      await tester.pumpAndSettle();
      expect(
        container.read(appSettingsProvider).value?.favoriteFoodBrands,
        <String>['皇家', '渴望'],
      );
      expect(find.byKey(const ValueKey<String>('favorite-brand-渴望')), findsOneWidget);
      expect(addFavBtn, findsNothing);

      // 切换到「换粮」，单位切换为 kg，并点击 1.5 kg 预设
      final Finder switchAction = find.byKey(
        const ValueKey<String>('food-action-switch'),
      );
      await tester.ensureVisible(switchAction);
      await tester.pumpAndSettle();
      await tester.tap(switchAction);
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('food-unit-kg')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('food-unit-kg')));
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('food-weight-preset-1.5-kg')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('food-weight-preset-1.5-kg')),
      );
      await tester.pump();

      // 保存记录
      await tester.ensureVisible(find.text('保存'));
      await tester.tap(find.text('保存'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final List<CatRecord> saved = (await tester.runAsync(
        () => RecordRepository(db)
            .watchRecent(catId, RecordType.foodChange, limit: 5)
            .first,
      ))!;
      expect(saved, hasLength(1));
      expect(saved.single.textValue, '渴望');
      final Map<String, dynamic> extra =
          jsonDecode(saved.single.extraJson!) as Map<String, dynamic>;
      expect(extra['foodAction'], 'switch');
      expect(extra['foodWeight'], 1.5);
      expect(extra['foodWeightUnit'], 'kg');

      // 重新以编辑模式打开该记录，验证字段完整回填
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            key: const ValueKey<String>('edit-app'),
            home: Scaffold(
              body: RecordSheet(
                catId: catId,
                type: RecordType.foodChange,
                initialNow: now,
                editingRecord: saved.single,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(
              find.byKey(const ValueKey<String>('food-action-switch')),
            )
            .selected,
        isTrue,
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey<String>('food-brand-field')),
            )
            .controller
            ?.text,
        '渴望',
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey<String>('food-weight-field')),
            )
            .controller
            ?.text,
        '1.5',
      );
      expect(
        tester
            .widget<ChoiceChip>(
              find.byKey(const ValueKey<String>('food-unit-kg')),
            )
            .selected,
        isTrue,
      );

      // 删除常用品牌「渴望」后应从常用列表中移除，且重新显示「添加到常用品牌」
      final InputChip chip = tester.widget<InputChip>(
        find.byKey(const ValueKey<String>('favorite-brand-渴望')),
      );
      chip.onDeleted!();
      await tester.pumpAndSettle();
      expect(
        container.read(appSettingsProvider).value?.favoriteFoodBrands,
        <String>['皇家'],
      );
      expect(addFavBtn, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/tile_repository.dart';
import 'package:cat_app/features/drawer/category_drawer.dart';
import 'package:cat_app/features/home/tile_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late String catId;

  setUp(() async {
    db = createTestDatabase();
    final Cat cat = await CatRepository(db).create(name: '测试猫');
    catId = cat.id;
  });

  tearDown(() => db.close());

  Future<void> pumpDrawer(
    WidgetTester tester, {
    ValueChanged<RecordType>? onOpenRecord,
    bool reduceMotion = false,
    TileRepository? repository,
    bool gridMounted = false,
  }) async {
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          if (repository != null)
            tileRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reduceMotion),
            child: child!,
          ),
          home: Scaffold(
            body: Stack(
              children: <Widget>[
                if (gridMounted)
                  TileMotionAnchor(
                    catId: catId,
                    role: TileMotionRole.grid,
                    child: const SizedBox(width: 300, height: 112),
                  ),
                CategoryDrawer(
                  catId: catId,
                  onOpenRecord: onOpenRecord ?? (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('添加记录').first);
    // The first frame establishes the spring's clock. Then cover its settling
    // time and the final row's 760 ms stagger + 240 ms entrance explicitly.
    await tester.pump();
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CategoryDrawer)),
    );
    await container.read(tilesProvider(catId).future);
    await tester.pump();
  }

  testWidgets('抽屉展示四类和全部16种记录各一次', (WidgetTester tester) async {
    await pumpDrawer(tester);

    for (final RecordCategory category in RecordCategory.values) {
      expect(find.text(category.label), findsOneWidget);
    }
    for (final RecordType type in RecordType.values) {
      expect(find.text(type.label), findsOneWidget);
    }
  });

  testWidgets('点击行打开对应记录类型', (WidgetTester tester) async {
    RecordType? opened;
    await pumpDrawer(tester, onOpenRecord: (RecordType type) => opened = type);

    await tester.scrollUntilVisible(
      find.text('日记'),
      300,
      scrollable: find.byType(Scrollable),
    );
    await tester.tap(find.text('日记'));
    expect(opened, RecordType.diary);
  });

  testWidgets('添加和移除磁贴跟随数据库状态', (WidgetTester tester) async {
    await pumpDrawer(tester);

    await tester.scrollUntilVisible(
      find.text('日记'),
      300,
      scrollable: find.byType(Scrollable),
    );
    final Finder row = find.ancestor(
      of: find.text('日记'),
      matching: find.byType(ListTile),
    );
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.add)),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(of: row, matching: find.byIcon(Icons.add)),
    );
    await tester.pump();
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.remove)),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(of: row, matching: find.byIcon(Icons.remove)),
    );
    await tester.pump();
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.add)),
      findsOneWidget,
    );
  });

  testWidgets('添加提交失败保留抽屉，取消待飞行状态并恢复按钮', (tester) async {
    await pumpDrawer(
      tester,
      repository: _AddFailsRepository(db),
      gridMounted: true,
    );
    final panel = find.byKey(const ValueKey('category-drawer-panel'));
    final height = tester.getSize(panel).height;
    final row = find.byKey(const ValueKey('drawer-row-temperature'));
    final button = find.descendant(of: row, matching: find.byType(IconButton));
    await tester.tap(button);
    await tester.pump();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CategoryDrawer)),
    );
    expect(
      container.read(tileFlightProvider).isArriving((
        catId: catId,
        type: RecordType.temperature,
      )),
      isFalse,
    );
    expect(find.text('添加没保存成功'), findsOneWidget);
    expect(find.byKey(const ValueKey('tile-flying-icon')), findsNothing);
    expect(tester.getSize(panel).height, height);
    expect(tester.widget<IconButton>(button).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('移除提交失败保留真实磁贴，显示猫爪提示', (tester) async {
    await TileRepository(db).add(catId, RecordType.temperature);
    await pumpDrawer(tester, repository: _RemoveFailsRepository(db));
    final row = find.byKey(const ValueKey('drawer-row-temperature'));
    await tester.tap(
      find.descendant(of: row, matching: find.byIcon(Icons.remove)),
    );
    await tester.pump();
    expect(find.text('移除没保存成功'), findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.remove)),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('tile-flying-icon')), findsNothing);
    final alive = await tester.runAsync(
      () => TileRepository(db).watchForCat(catId).first,
    );
    expect(alive!.any((tile) => tile.recordType == 'temperature'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('超过 8 格时仍可继续添加磁贴且不显示先移除一个', (WidgetTester tester) async {
    final TileRepository tiles = TileRepository(db);
    for (final RecordType type in <RecordType>[
      RecordType.weight,
      RecordType.dewormInternal,
      RecordType.dewormExternal,
      RecordType.vaccine,
      RecordType.checkup,
      RecordType.medication,
      RecordType.bath,
      RecordType.temperature,
    ]) {
      await tiles.add(catId, type);
    }
    expect(await tiles.usedSlots(catId), 9);
    await pumpDrawer(tester);

    await tester.scrollUntilVisible(
      find.text('日记'),
      300,
      scrollable: find.byType(Scrollable),
    );
    final Finder row = find.ancestor(
      of: find.text('日记'),
      matching: find.byType(ListTile),
    );
    final Finder add = find.descendant(
      of: row,
      matching: find.byIcon(Icons.add),
    );
    expect(add, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text('先移除一个')),
      findsNothing,
    );
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(of: add, matching: find.byType(IconButton)),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(add);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      await tester.runAsync(() => tiles.usedSlots(catId)),
      10,
    );
  });

  testWidgets('拖动抽屉吸附到半屏和全屏三档', (WidgetTester tester) async {
    await pumpDrawer(tester);

    final Finder panel = find.byKey(
      const ValueKey<String>('category-drawer-panel'),
    );
    final Finder handle = find.byKey(
      const ValueKey<String>('category-drawer-drag-handle'),
    );
    final double initialHeight = tester.getSize(panel).height;
    await tester.drag(handle, const Offset(0, -300));
    await tester.pump();
    for (var frame = 0; frame < 15; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final double expandedHeight = tester.getSize(panel).height;
    expect(expandedHeight, greaterThan(initialHeight));
    expect(
      expandedHeight,
      closeTo(tester.getSize(find.byType(Scaffold)).height, 0.5),
    );
  });

  testWidgets('轻点展开经过缓动过渡，随后吸附到半屏', (tester) async {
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
    final panel = find.byKey(const ValueKey<String>('category-drawer-panel'));
    final before = tester.getSize(panel).height;
    await tester.tap(find.text('添加记录').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    final during = tester.getSize(panel).height;
    expect(during, greaterThan(before));
    expect(
      during,
      lessThan(tester.getSize(find.byType(Scaffold)).height * 0.52),
    );
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      tester.getSize(panel).height,
      closeTo(tester.getSize(find.byType(Scaffold)).height * 0.52, 0.5),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('大字体展开时工具栏有足够高度且不溢出', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(3),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: CategoryDrawer(catId: catId, onOpenRecord: (_) {}),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('添加记录').first);
    await tester.pump();
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
    }
    expect(
      tester.getSize(find.byKey(const ValueKey('category-drawer-panel'))).height,
      greaterThan(300),
    );
  });

  testWidgets('减弱动画时抽屉立即展开且内容可操作', (tester) async {
    RecordType? opened;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: CategoryDrawer(
              catId: catId,
              onOpenRecord: (type) => opened = type,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('添加记录').first);
    await tester.pump();
    final panel = find.byKey(const ValueKey<String>('category-drawer-panel'));
    expect(tester.getSize(panel).height, greaterThan(300));
    expect(find.byType(TweenAnimationBuilder<double>), findsNothing);
    await tester.tap(find.text('体重'));
    expect(opened, RecordType.weight);
    expect(tester.takeException(), isNull);
  });

  testWidgets('错峰入场尚未结束时离开页面会取消所有动画', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: false),
            child: child!,
          ),
          home: Scaffold(
            body: CategoryDrawer(catId: catId, onOpenRecord: (_) {}),
          ),
        ),
      ),
    );
    await tester.tap(find.text('添加记录').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    expect(
      find.byType(TweenAnimationBuilder<double>),
      findsNWidgets(RecordType.values.length + RecordCategory.values.length),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.takeException(), isNull);
  });
}

class _AddFailsRepository extends TileRepository {
  _AddFailsRepository(super.db);

  @override
  Future<bool> add(
    String catId,
    RecordType type, {
    TileSize size = TileSize.small,
  }) async => throw StateError('磁盘写入失败');
}

class _RemoveFailsRepository extends TileRepository {
  _RemoveFailsRepository(super.db);

  @override
  Future<void> remove(String catId, RecordType type) async =>
      throw StateError('磁盘写入失败');
}

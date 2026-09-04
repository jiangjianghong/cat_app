import 'package:cat_app/core/utils/haptics.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/data/repositories/tile_repository.dart';
import 'package:cat_app/data/seed_service.dart';
import 'package:cat_app/features/home/tile_edit_mode.dart';
import 'package:cat_app/features/home/widgets/tile_card.dart';
import 'package:cat_app/features/home/widgets/tile_grid.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

class FakeHaptics implements Haptics {
  int clicks = 0;

  @override
  Future<void> selectionClick() async => clicks++;
}

/// 代替 `pumpAndSettle`。
///
/// 网格里有两处无限循环动画，settle 必定等到超时：数据到达前磁贴渲染带
/// shimmer 的骨架；种子数据里第一只猫的疫苗已逾期，逾期倒计时那行挂着
/// 无限呼吸 fade。改用确定时长的 pump——落位弹簧约 300-400ms、磁贴离场
/// 240ms，1 秒足够覆盖动画加一次数据库往返。
Future<void> settle(WidgetTester tester) async {
  for (int i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  late AppDatabase db;
  late TileRepository tiles;
  late String catId;
  late ProviderContainer container;

  setUp(() async {
    db = createTestDatabase();
    await SeedService(CatRepository(db), RecordRepository(db)).seedIfEmpty();
    tiles = TileRepository(db);
    catId = (await CatRepository(db).watchAll().first).first.id;
  });

  tearDown(() async => db.close());

  /// 种子给每只猫 4 块磁贴：体重 wide + 体内驱虫/洗澡/疫苗 small，共 5 格。
  ///
  /// 宽度钉在 320：`(320 - 12) / 2 = 154` 整除，小格中心落在整数坐标上，
  /// 拖拽时算出的插入索引不受浮点误差影响。
  Future<void> pumpGrid(WidgetTester tester, {Haptics? haptics}) async {
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        if (haptics != null) hapticsProvider.overrideWithValue(haptics),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: TileGrid(catId: catId, accent: const Color(0xFFE8A87C)),
            ),
          ),
        ),
      ),
    );
    // 磁贴要等数据库 stream 到达后才 mount，一次 pump 追不上整条链路。
    for (int i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    // flutter_animate 在每个 _AnimateState.initState 里排一个 Duration.zero 的
    // Timer（入场错峰的 delay）。不带时长的 pump() 不推进假时钟、这些 Timer 不
    // 会烧掉，测试结束时框架会因为「A Timer is still pending」判定失败。所以
    // 先 elapse 一次把它们烧掉（此时树还在，_play 不会打到已 dispose 的
    // controller），再卸载整棵树。
    addTearDown(() async {
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }

  /// 长按进入编辑态，并等 ✕ 的进场弹簧落定。
  ///
  /// ✕ 是 scale 0→1 弹进来的，而且刻意没关 transformHitTests：刚冒头那几帧缩得
  /// 接近 0，点不到。删除是不可逆操作，不该在还看不见的时候就能被误触——所以
  /// 测试也必须等它长出来再点，而不是在同一帧就 tap。
  Future<void> enterEditMode(WidgetTester tester) async {
    await tester.longPress(find.byType(TileCard).first);
    await settle(tester);
  }

  /// 在真实异步区读数据库。
  ///
  /// 直接在测试体里 `await` 一个 drift Future 会永久挂住：`testWidgets` 的
  /// fakeAsync 在测试体挂起时只 flush microtask、不跑 timer，而 drift 的 query
  /// stream 会排 timer。表现是「did not complete」而不是断言失败，很难认。
  /// widget 树里的数据库调用不受影响——`pump()` 会 elapse 假时钟，timer 照跑。
  Future<List<Tile>> dbTiles(WidgetTester tester) async =>
      (await tester.runAsync(() => tiles.watchForCat(catId).first))!;

  Future<List<String>> orderedTypes(WidgetTester tester) async =>
      (await dbTiles(tester)).map((Tile t) => t.recordType).toList();

  testWidgets('长按磁贴进入编辑态', (WidgetTester tester) async {
    await pumpGrid(tester);
    expect(container.read(tileEditModeProvider), isFalse);

    await enterEditMode(tester);

    expect(container.read(tileEditModeProvider), isTrue);
    expect(find.byIcon(Icons.close), findsNWidgets(4));
  });

  testWidgets('长按后不抬手继续拖，松手把新顺序落库', (WidgetTester tester) async {
    await pumpGrid(tester);
    expect(await orderedTypes(tester), <String>[
      'weight',
      'dewormInternal',
      'bath',
      'vaccine',
    ]);

    // 体重是 wide、独占第一行；把它按住拖到最后一块的位置上。
    final Offset start = tester.getCenter(find.byType(TileCard).first);
    final Offset end = tester.getCenter(find.byType(TileCard).last);

    final TestGesture gesture = await tester.startGesture(start);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await gesture.moveTo(end);
    await tester.pump();
    await gesture.up();
    await settle(tester);

    expect(
      await orderedTypes(tester),
      <String>['dewormInternal', 'bath', 'vaccine', 'weight'],
      reason: '拖到最后一位就该排到最后一位',
    );
  });

  testWidgets('点 ✕ 后磁贴被软删除，且能从抽屉重新加回来', (
    WidgetTester tester,
  ) async {
    await pumpGrid(tester);
    await enterEditMode(tester);

    await tester.tap(find.byIcon(Icons.close).first);
    await settle(tester);

    expect(await orderedTypes(tester), isNot(contains('weight')));
    // 软删除 + 部分唯一索引仍然工作：同类型能再加回来。
    expect(
      await tester.runAsync(() => tiles.add(catId, RecordType.weight)),
      isTrue,
    );
  });

  testWidgets('双击 small 磁贴换成 wide', (WidgetTester tester) async {
    await pumpGrid(tester);
    await enterEditMode(tester);

    // 第二块是体内驱虫，small。
    await tester.tap(find.byType(TileCard).at(1));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byType(TileCard).at(1));
    await settle(tester);

    final List<Tile> list = await dbTiles(tester);
    expect(
      list.firstWhere((Tile t) => t.recordType == 'dewormInternal').size,
      TileSize.wide,
    );
  });

  testWidgets('8 格已满时双击放大被拒绝并提示', (WidgetTester tester) async {
    // 种子 5 格，再加 3 块 small 顶满 8 格。
    await tester.runAsync(() async {
      await tiles.add(catId, RecordType.temperature);
      await tiles.add(catId, RecordType.checkup);
      await tiles.add(catId, RecordType.brushing);
      expect(await tiles.usedSlots(catId), 8);
    });

    await pumpGrid(tester);
    await enterEditMode(tester);

    await tester.tap(find.byType(TileCard).at(1));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byType(TileCard).at(1));
    await settle(tester);

    expect(find.text('先移除一个'), findsOneWidget);
    final List<Tile> list = await dbTiles(tester);
    expect(
      list.firstWhere((Tile t) => t.recordType == 'dewormInternal').size,
      TileSize.small,
      reason: '放不下就不该改',
    );
  });

  testWidgets('拖拽每换一次位就触发一次触觉反馈', (WidgetTester tester) async {
    final FakeHaptics haptics = FakeHaptics();
    await pumpGrid(tester, haptics: haptics);

    final Offset start = tester.getCenter(find.byType(TileCard).first);
    final Offset end = tester.getCenter(find.byType(TileCard).last);

    final TestGesture gesture = await tester.startGesture(start);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    final int afterPickUp = haptics.clicks;
    expect(afterPickUp, 1, reason: '抬起磁贴时响一次');

    await gesture.moveTo(end);
    await tester.pump();
    await gesture.up();
    await settle(tester);

    expect(haptics.clicks, greaterThan(afterPickUp), reason: '换位时还要再响');
  });

  testWidgets('删到一块不剩时显示空态并自动退出编辑态', (WidgetTester tester) async {
    await tester.runAsync(() async {
      for (final RecordType type in <RecordType>[
        RecordType.weight,
        RecordType.dewormInternal,
        RecordType.bath,
      ]) {
        await tiles.remove(catId, type);
      }
    });

    await pumpGrid(tester);
    await enterEditMode(tester);

    await tester.tap(find.byIcon(Icons.close).first);
    await settle(tester);

    expect(find.text('还没有磁贴 · 从下面抽屉添加'), findsOneWidget);
    expect(container.read(tileEditModeProvider), isFalse);
  });
}

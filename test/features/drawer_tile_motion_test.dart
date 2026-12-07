import 'dart:async';

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/features/drawer/category_drawer.dart';
import 'package:cat_app/features/home/drawer_motion.dart';
import 'package:cat_app/features/home/tile_edit_mode.dart';
import 'package:cat_app/features/home/tile_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const catId = 'motion-cat';
  const tileKey = (catId: catId, type: RecordType.temperature);

  testWidgets('抽屉的真实高度同时驱动首页缩放模糊与编辑态复位', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tilesProvider(catId).overrideWith((_) => Stream.value(<Tile>[])),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: <Widget>[
                const Positioned.fill(
                  child: DrawerHomeTransform(
                    child: ColoredBox(color: Colors.red),
                  ),
                ),
                CategoryDrawer(catId: catId, onOpenRecord: (_) {}),
              ],
            ),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CategoryDrawer)),
    );
    final motion = container.read(drawerMotionProvider);
    expect(motion.progress, 0);
    expect(
      tester.widget<ImageFiltered>(find.byType(ImageFiltered)).enabled,
      isFalse,
    );
    await tester.tap(find.text('添加记录').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    expect(motion.progress, greaterThan(0));
    expect(motion.progress, lessThan(1));
    final scale = tester.widget<Transform>(
      find.byKey(const ValueKey('drawer-home-scale')),
    );
    expect(
      scale.transform.entry(0, 0),
      closeTo(1 - 0.06 * motion.progress, 0.0001),
    );
    for (int i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(motion.progress, closeTo(1, 0.001));
    expect(
      tester.widget<ImageFiltered>(find.byType(ImageFiltered)).enabled,
      isTrue,
    );
    container.read(tileEditModeProvider.notifier).enter();
    await tester.pump();
    expect(motion.progress, 0);
    expect(tester.takeException(), isNull);
  });

  Future<({ProviderContainer container, BuildContext context})> pumpAnchors(
    WidgetTester tester, {
    bool reduceMotion = false,
  }) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    late BuildContext sourceContext;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reduceMotion),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                sourceContext = context;
                return const Stack(
                  children: <Widget>[
                    Positioned(
                      left: 220,
                      top: 80,
                      width: 140,
                      height: 112,
                      child: TileMotionAnchor(
                        catId: catId,
                        type: RecordType.temperature,
                        role: TileMotionRole.tile,
                        child: ColoredBox(
                          key: ValueKey('destination-tile'),
                          color: Colors.orange,
                        ),
                      ),
                    ),
                    Positioned(
                      left: 40,
                      top: 450,
                      width: 24,
                      height: 24,
                      child: TileMotionAnchor(
                        catId: catId,
                        type: RecordType.temperature,
                        role: TileMotionRole.drawerRow,
                        child: Icon(Icons.thermostat),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    addTearDown(() async {
      container.read(tileFlightProvider).cancelCat(catId);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    return (container: container, context: sourceContext);
  }

  testWidgets('图标从真实抽屉矩形沿弧线飞向真实槽位并揭示磁贴', (tester) async {
    final harness = await pumpAnchors(tester);
    final flights = harness.container.read(tileFlightProvider);
    final source = flights.rectFor(
      catId,
      tileKey.type,
      TileMotionRole.drawerRow,
    )!;
    final target = flights.rectFor(catId, tileKey.type, TileMotionRole.tile)!;
    expect(
      target,
      tester.getRect(find.byKey(const ValueKey('destination-tile'))),
    );
    final ticket = flights.prepareArrival(tileKey);
    unawaited(
      flights.flyToTile(
        context: harness.context,
        ticket: ticket,
        source: source,
      ),
    );
    await tester.pump();
    await tester.pump();
    final flying = find.byKey(const ValueKey('tile-flying-icon'));
    expect(flying, findsOneWidget);
    expect(flights.isArriving(tileKey), isTrue);
    await tester.pump(const Duration(milliseconds: 120));
    final current = tester.getCenter(flying);
    final t =
        (current.dx - source.center.dx) / (target.center.dx - source.center.dx);
    final lineY = source.center.dy + (target.center.dy - source.center.dy) * t;
    expect(current.dy, lessThan(lineY - 1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(flying, findsNothing);
    expect(flights.isArriving(tileKey), isFalse);
    expect(flights.landingFor(tileKey), greaterThan(0));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('切猫取消飞行与待揭示状态，不留下透明磁贴', (tester) async {
    final harness = await pumpAnchors(tester);
    final flights = harness.container.read(tileFlightProvider);
    final ticket = flights.prepareArrival(tileKey);
    unawaited(
      flights.flyToTile(
        context: harness.context,
        ticket: ticket,
        source: flights.rectFor(catId, tileKey.type, TileMotionRole.drawerRow),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('tile-flying-icon')), findsOneWidget);
    flights.cancelCat(catId);
    await tester.pump();
    expect(find.byKey(const ValueKey('tile-flying-icon')), findsNothing);
    expect(flights.isArriving(tileKey), isFalse);
    expect(flights.landingFor(tileKey), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('减弱动画不生成飞行overlay，立即展示成功磁贴', (tester) async {
    final harness = await pumpAnchors(tester, reduceMotion: true);
    final flights = harness.container.read(tileFlightProvider);
    final ticket = flights.prepareArrival(tileKey);
    await flights.flyToTile(
      context: harness.context,
      ticket: ticket,
      source: flights.rectFor(catId, tileKey.type, TileMotionRole.drawerRow),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('tile-flying-icon')), findsNothing);
    expect(flights.isArriving(tileKey), isFalse);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('移除图标反向飞回抽屉，缺少真实目标时安全跳过', (tester) async {
    final harness = await pumpAnchors(tester);
    final flights = harness.container.read(tileFlightProvider);
    unawaited(
      flights.flyToDrawer(
        context: harness.context,
        key: tileKey,
        source: flights.rectFor(catId, tileKey.type, TileMotionRole.tile),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('tile-flying-icon')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.byKey(const ValueKey('tile-flying-icon')), findsNothing);
    await flights.flyToDrawer(
      context: harness.context,
      key: (catId: 'missing-cat', type: tileKey.type),
      source: const Rect.fromLTWH(10, 10, 20, 20),
    );
    expect(find.byKey(const ValueKey('tile-flying-icon')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

import 'dart:math' as math;

import 'package:cat_app/core/widgets/cream_card.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/features/home/widgets/tile_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

/// 卡片相对整块磁贴的绘制缩放，也就是离场动画此刻把它压到了多少。
///
/// 断言这个而不是 `find.byType(Transform)`：抖动层、✕、CreamCard 的按下回弹
/// 各自都有一个 Transform，靠类型分不清是哪一个。取到 TileCard 的 Stack 为止，
/// 路上只有离场缩放与抖动旋转。
///
/// 算的是 x 轴基向量的长度，不用 `Matrix4.getMaxScaleOnAxis()`：后者取三根轴里
/// 最长的那根，而 `Transform.scale` 只缩 x/y，z 恒为 1——磁贴缩到 0 时它照样
/// 返回 1，断言会永远为真。旋转不改变基向量长度，所以抖动不干扰。
double exitScale(WidgetTester tester) {
  final RenderBox card = tester.renderObject<RenderBox>(
    find.byType(CreamCard),
  );
  final RenderBox stack = tester.renderObject<RenderBox>(
    find.byType(TileCard),
  );
  final Matrix4 m = card.getTransformTo(stack);
  return math.sqrt(
    m.entry(0, 0) * m.entry(0, 0) + m.entry(1, 0) * m.entry(1, 0),
  );
}

Tile makeTile(String recordType, {TileSize size = TileSize.small}) => Tile(
      id: 'tile-$recordType',
      catId: 'cat-1',
      recordType: recordType,
      size: size,
      sortOrder: 0,
      createdAt: 0,
      updatedAt: 0,
    );

class _Harness extends StatefulWidget {
  const _Harness({required this.db, required this.builder});

  final AppDatabase db;
  final Widget Function(Animation<double> jiggle) builder;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> with SingleTickerProviderStateMixin {
  late final AnimationController c =
      AnimationController(vsync: this, duration: const Duration(seconds: 1))
        ..value = 0.25; // 固定相位，测试不依赖时间推进

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ProviderScope(
        // 用内存库而非默认 provider：默认 databaseProvider 会去 app 文档目录开
        // 真实文件，测试环境里没有 path_provider 插件。
        overrides: [databaseProvider.overrideWithValue(widget.db)],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(width: 160, height: 112, child: widget.builder(c)),
          ),
        ),
      );
}

void main() {
  late AppDatabase db;

  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  /// 挂上磁贴并等到 [TileState] 落地。
  ///
  /// 数据流到达前 TileContent 渲染的是带 shimmer 的骨架，那是个无限循环动画，
  /// 留着它 pumpAndSettle 永远等不到收敛。空库会很快收敛成 TileEmpty。
  Future<void> pumpCard(
    WidgetTester tester,
    Widget Function(Animation<double> jiggle) builder,
  ) async {
    await tester.pumpWidget(_Harness(db: db, builder: builder));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('非编辑态不显示 ✕、不抖动', (WidgetTester tester) async {
    await pumpCard(
      tester,
      (Animation<double> j) => TileCard(
        tile: makeTile('bath'),
        accent: const Color(0xFFE8A87C),
        editing: false,
        jiggle: j,
      ),
    );

    expect(find.byIcon(Icons.close), findsNothing);
    expect(find.byKey(kJiggleKey), findsNothing);
  });

  testWidgets('编辑态显示 ✕ 并在抖动', (WidgetTester tester) async {
    await pumpCard(
      tester,
      (Animation<double> j) => TileCard(
        tile: makeTile('bath'),
        accent: const Color(0xFFE8A87C),
        editing: true,
        jiggle: j,
        onRemove: () async => true,
      ),
    );

    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(find.byKey(kJiggleKey), findsOneWidget);
  });

  testWidgets('reduceMotion 为真时编辑态也不抖动', (WidgetTester tester) async {
    await pumpCard(
      tester,
      (Animation<double> j) => TileCard(
        tile: makeTile('bath'),
        accent: const Color(0xFFE8A87C),
        editing: true,
        jiggle: j,
        reduceMotion: true,
        onRemove: () async => true,
      ),
    );

    expect(find.byKey(kJiggleKey), findsNothing);
  });

  testWidgets('点 ✕ 先播离场动画，动画结束后才回调 onRemove', (WidgetTester tester) async {
    bool removed = false;
    await pumpCard(
      tester,
      (Animation<double> j) => TileCard(
        tile: makeTile('bath'),
        accent: const Color(0xFFE8A87C),
        editing: true,
        jiggle: j,
        onRemove: () async => removed = true,
      ),
    );

    await tester.tap(find.byIcon(Icons.close));
    await tester.pump(const Duration(milliseconds: 60));
    expect(removed, isFalse, reason: '先落库会让磁贴从树上消失，离场动画没机会播');

    await tester.pumpAndSettle();
    expect(removed, isTrue);
  });

  testWidgets('编辑态双击触发换尺寸，单击不打开记录弹窗', (WidgetTester tester) async {
    bool toggled = false;
    bool opened = false;

    await pumpCard(
      tester,
      (Animation<double> j) => TileCard(
        tile: makeTile('bath'),
        accent: const Color(0xFFE8A87C),
        editing: true,
        jiggle: j,
        onToggleSize: () => toggled = true,
        onOpenRecord:
            ({
              required String catId,
              required RecordType type,
              required Rect sourceRect,
            }) => opened = true,
      ),
    );

    await tester.tap(find.byType(TileCard));
    await tester.pump(const Duration(milliseconds: 400));
    expect(opened, isFalse, reason: '编辑态里单击磁贴什么也不做');

    await tester.tap(find.byType(TileCard));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byType(TileCard));
    await tester.pumpAndSettle();
    expect(toggled, isTrue);
  });

  testWidgets('✕ 的命中区比圆圈大：往磁贴内侧偏 14px 仍能删除', (
    WidgetTester tester,
  ) async {
    bool removed = false;
    await pumpCard(
      tester,
      (Animation<double> j) => TileCard(
        tile: makeTile('bath'),
        accent: const Color(0xFFE8A87C),
        editing: true,
        jiggle: j,
        onRemove: () async => removed = true,
      ),
    );

    // 圆圈只有 22px（半边 11px），还有 6px 探到磁贴外面根本点不到——hitTest
    // 先做 size.contains。所以命中区要朝磁贴内侧撑开，让落在磁贴内的有效区
    // 不小于 WCAG 2.2 要求的 24×24。偏 14px 已经出了圆圈，仍然要能删。
    final Offset center = tester.getCenter(find.byIcon(Icons.close));
    await tester.tapAt(center + const Offset(-14, 14));
    await tester.pumpAndSettle();

    expect(removed, isTrue, reason: '点不准的代价是误删或反复戳');
  });

  testWidgets('onRemove 报落库失败时，磁贴还原成可见且能重试', (
    WidgetTester tester,
  ) async {
    int calls = 0;
    await pumpCard(
      tester,
      (Animation<double> j) => TileCard(
        tile: makeTile('bath'),
        accent: const Color(0xFFE8A87C),
        editing: true,
        jiggle: j,
        onRemove: () async {
          calls++;
          return false;
        },
      ),
    );

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(calls, 1);
    // 离场动画已经把磁贴缩到 0。落库失败若不还原，格子里就留着一块看不见却
    // 占位的幽灵磁贴，而防重入守卫又挡住重试，只能靠切猫或重建页面自愈。
    expect(exitScale(tester), closeTo(1, 0.01), reason: '磁贴要重新可见');

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(calls, 2, reason: '还原之后必须能再删一次');
  });
}

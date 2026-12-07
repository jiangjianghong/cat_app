import 'dart:math' as math;

import 'package:cat_app/core/widgets/cream_card.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/models/tile_state.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/features/home/widgets/tile_card.dart';
import 'package:cat_app/features/home/widgets/tile_display_batch.dart';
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
  final RenderBox card = tester.renderObject<RenderBox>(find.byType(CreamCard));
  final RenderBox stack = tester.renderObject<RenderBox>(find.byType(TileCard));
  final Matrix4 m = card.getTransformTo(stack);
  return math.sqrt(
    m.entry(0, 0) * m.entry(0, 0) + m.entry(1, 0) * m.entry(1, 0),
  );
}

double jiggleAngle(WidgetTester tester) {
  final Transform rotation = tester.widget<Transform>(
    find
        .descendant(
          of: find.byKey(kJiggleKey),
          matching: find.byType(Transform),
        )
        .first,
  );
  return math.atan2(
    rotation.transform.entry(1, 0),
    rotation.transform.entry(0, 0),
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

class _HarnessState extends State<_Harness>
    with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..value = 0.25; // 固定相位，测试不依赖时间推进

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

  testWidgets('历史点击有 44 像素区域且不触发主体录入', (WidgetTester tester) async {
    int records = 0;
    String? history;
    await pumpCard(
      tester,
      (Animation<double> j) => TileCard(
        tile: makeTile('bath'),
        accent: const Color(0xFFE8A87C),
        editing: false,
        jiggle: j,
        onOpenRecord:
            ({
              required String catId,
              required RecordType type,
              required Rect sourceRect,
            }) => records++,
        onOpenHistory: ({required String catId, required RecordType type}) =>
            history = '$catId:${type.storageKey}',
      ),
    );
    final Finder button = find.bySemanticsLabel('查看洗澡历史');
    expect(tester.getSize(button), const Size(44, 44));
    final Rect rect = tester.getRect(button);
    await tester.tapAt(rect.topLeft + const Offset(2, 40));
    await tester.pump();
    expect(history, 'cat-1:bath');
    expect(records, 0);
    await tester.tapAt(
      tester.getRect(find.byType(TileCard)).bottomLeft + const Offset(20, -20),
    );
    await tester.pump();
    expect(records, 1);
  });

  testWidgets('编辑态完全不挂载历史按钮', (WidgetTester tester) async {
    await pumpCard(
      tester,
      (Animation<double> j) => TileCard(
        tile: makeTile('bath'),
        accent: const Color(0xFFE8A87C),
        editing: true,
        jiggle: j,
        onOpenHistory: ({required String catId, required RecordType type}) {},
      ),
    );
    expect(find.bySemanticsLabel('查看洗澡历史'), findsNothing);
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

  testWidgets('抖动可注入固定相位，测试不依赖随机数', (tester) async {
    await pumpCard(
      tester,
      (j) => TileCard(
        tile: makeTile('bath'),
        accent: Colors.orange,
        editing: true,
        jiggle: j,
        jigglePhase: 0,
      ),
    );
    expect(jiggleAngle(tester), closeTo(0.8 * math.pi / 180, 1e-10));
  });

  testWidgets('每实例随机相位在重建和重新编辑后保持不变', (tester) async {
    final editing = ValueNotifier<bool>(true);
    addTearDown(editing.dispose);
    await pumpCard(
      tester,
      (j) => ValueListenableBuilder<bool>(
        valueListenable: editing,
        builder: (context, value, _) => TileCard(
          tile: makeTile('bath'),
          accent: Colors.orange,
          editing: value,
          jiggle: j,
        ),
      ),
    );
    final initialState = tester.state(find.byType(TileCard));
    final angle = jiggleAngle(tester);
    editing.value = false;
    await tester.pump();
    expect(find.byKey(kJiggleKey), findsNothing);
    editing.value = true;
    await tester.pump();
    expect(tester.state(find.byType(TileCard)), same(initialState));
    expect(jiggleAngle(tester), closeTo(angle, 1e-12));
  });

  testWidgets('只有逾期磁贴有柔和光晕，呼吸不改变磁贴尺寸', (tester) async {
    final data = ValueNotifier<TileDisplayData>(
      TileDisplayData(
        state: TileCountdown(
          daysRemaining: -2,
          progress: 1,
          dueAt: DateTime(2026, 11, 29),
        ),
      ),
    );
    addTearDown(data.dispose);
    await pumpCard(
      tester,
      (j) => ValueListenableBuilder<TileDisplayData>(
        valueListenable: data,
        builder: (context, value, _) => TileCard(
          tile: makeTile('vaccine'),
          accent: Colors.orange,
          editing: false,
          jiggle: j,
          displayData: value,
        ),
      ),
    );
    final glow = find.byKey(const ValueKey<String>('tile-overdue-glow'));
    BoxDecoration decoration() =>
        tester.widget<DecoratedBox>(glow).decoration as BoxDecoration;
    final firstShadow = decoration().boxShadow!.single;
    final size = tester.getSize(find.byType(TileCard));
    expect(firstShadow.color.r, greaterThan(firstShadow.color.g));
    expect(firstShadow.color.a, greaterThan(0));
    expect(firstShadow.color.a, lessThanOrEqualTo(0.2));
    await tester.pump(const Duration(milliseconds: 400));
    expect(decoration().boxShadow!.single.color, isNot(firstShadow.color));
    expect(tester.getSize(find.byType(TileCard)), size);
    expect(find.text('逾期 2 天'), findsOneWidget);

    data.value = TileDisplayData(
      state: TileCountdown(
        daysRemaining: 2,
        progress: 0.5,
        dueAt: DateTime(2026, 12, 3),
      ),
    );
    await tester.pump();
    expect(decoration().boxShadow, isEmpty);
    expect(tester.getSize(find.byType(TileCard)), size);
  });

  testWidgets('逾期光晕显式暂停 ticker，减弱动画保留静态提示', (tester) async {
    final data = TileDisplayData(
      state: TileCountdown(
        daysRemaining: -2,
        progress: 1,
        dueAt: DateTime(2026, 11, 29),
      ),
    );
    Future<void> mount({bool ticker = true, bool reduce = false}) => pumpCard(
      tester,
      (j) => TickerMode(
        enabled: ticker,
        child: TileCard(
          tile: makeTile('vaccine'),
          accent: Colors.orange,
          editing: false,
          jiggle: j,
          reduceMotion: reduce,
          displayData: data,
        ),
      ),
    );
    final glow = find.byKey(const ValueKey<String>('tile-overdue-glow'));
    AnimationController controller() =>
        tester
                .widget<AnimatedBuilder>(
                  find
                      .ancestor(
                        of: glow,
                        matching: find.byType(AnimatedBuilder),
                      )
                      .first,
                )
                .animation
            as AnimationController;

    await mount();
    final breath = controller();
    expect(breath.isAnimating, isTrue);
    await mount(ticker: false);
    expect(controller(), same(breath));
    expect(breath.isAnimating, isFalse);
    final paused = breath.value;
    await tester.pump(const Duration(seconds: 2));
    expect(breath.value, paused);
    await mount();
    expect(controller(), same(breath));
    expect(breath.isAnimating, isTrue);
    await mount(reduce: true);
    expect(breath.isAnimating, isFalse);
    expect(
      (tester.widget<DecoratedBox>(glow).decoration as BoxDecoration)
          .boxShadow!
          .single
          .color
          .a,
      greaterThan(0),
    );
    expect(find.text('逾期 2 天'), findsOneWidget);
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

  testWidgets('✕ 的命中区比圆圈大：往磁贴内侧偏 14px 仍能删除', (WidgetTester tester) async {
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

  testWidgets('onRemove 报落库失败时，磁贴还原成可见且能重试', (WidgetTester tester) async {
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

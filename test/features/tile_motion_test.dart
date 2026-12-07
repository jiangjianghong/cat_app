import 'dart:async';

import 'package:cat_app/core/widgets/rolling_text.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/models/tile_state.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/features/home/widgets/tile_card.dart';
import 'package:cat_app/features/home/widgets/tile_content.dart';
import 'package:cat_app/features/home/widgets/tile_display_batch.dart';
import 'package:cat_app/features/home/widgets/weight_sparkline.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

CatRecord record(
  String id,
  double? value,
  int time, {
  int? deletedAt,
  String type = 'weight',
}) => CatRecord(
  id: id,
  catId: 'cat',
  type: type,
  occurredAt: time,
  numValue: value,
  createdAt: time,
  updatedAt: time,
  deletedAt: deletedAt,
);

Tile tile(String type) => Tile(
  id: 'tile-$type',
  catId: 'cat',
  recordType: type,
  size: TileSize.wide,
  sortOrder: 0,
  createdAt: 0,
  updatedAt: 0,
);

Future<void> mount(
  WidgetTester tester,
  Widget child, {
  bool reduce = false,
  bool ticking = true,
}) => tester.pumpWidget(
  ProviderScope(
    child: MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: TickerMode(
          enabled: ticking,
          child: Scaffold(
            body: SizedBox(width: 320, height: 112, child: child),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  test('趋势只保留真实有效体重，按发生时间排列，单条不编造第二点', () {
    final List<WeightTrendPoint> points = weightTrendPoints(<CatRecord>[
      record('new', 4.4, 30),
      record('old', 4.1, 10),
      record('missing', null, 20),
      record('nan', double.nan, 21),
      record('deleted', 3.1, 22, deletedAt: 40),
      record('temperature', 38.5, 23, type: 'temperature'),
    ]);
    expect(points.map((WeightTrendPoint p) => p.value), <double>[4.1, 4.4]);
    expect(points.map((WeightTrendPoint p) => p.occurredAt), <int>[10, 30]);
    expect(
      weightTrendPoints(<CatRecord>[record('only', 4.2, 10)]),
      hasLength(1),
    );
    expect(weightTrendPoints(const <CatRecord>[]), isEmpty);
  });

  testWidgets('数字跨整数位和中英文单位滚动，语义只播报完整最终值', (WidgetTester tester) async {
    final handle = tester.ensureSemantics();
    try {
      const TextStyle style = TextStyle(fontSize: 28);
      await mount(tester, const RollingText(text: '体重 9.9 kg', style: style));
      final State<StatefulWidget> state = tester.state(
        find.byType(RollingText),
      );
      await mount(tester, const RollingText(text: '体重 10.0 kg', style: style));
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.state(find.byType(RollingText)), same(state));
      expect(
        find.byKey(const ValueKey<String>('rolling-text-paint')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('体重 10.0 kg'), findsOneWidget);
      expect(find.bySemanticsLabel('体重 9.9 kg'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('体重 10.0 kg'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await mount(tester, const RollingText(text: '逾期 2 天', style: style));
      await tester.pump(const Duration(milliseconds: 100));
      await mount(tester, const RollingText(text: '今天到期', style: style));
      await tester.pumpAndSettle();
      expect(find.text('今天到期'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('滚动中减弱动画和TickerMode停用立即落到最终值，卸载无残留', (WidgetTester tester) async {
    const TextStyle style = TextStyle(fontSize: 24);
    await mount(tester, const RollingText(text: '-0.5 ℃', style: style));
    await mount(tester, const RollingText(text: '+1.2 ℃', style: style));
    await tester.pump(const Duration(milliseconds: 70));
    await mount(
      tester,
      const RollingText(text: '+1.2 ℃', style: style),
      reduce: true,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('rolling-text-paint')),
      findsNothing,
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
    await mount(
      tester,
      const RollingText(text: '还有 11 天', style: style),
      ticking: false,
    );
    await tester.pumpAndSettle();
    expect(find.text('还有 11 天'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('真实曲线绘制后脉搏运行，减弱动画与离屏停止且卸载安全', (WidgetTester tester) async {
    const List<WeightTrendPoint> points = <WeightTrendPoint>[
      WeightTrendPoint(occurredAt: 10, value: 4.1),
      WeightTrendPoint(occurredAt: 40, value: 4.3),
      WeightTrendPoint(occurredAt: 100, value: 4.2),
    ];
    const WeightSparkline chart = WeightSparkline(
      points: points,
      color: Colors.orange,
    );
    await mount(tester, chart);
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump(const Duration(milliseconds: 900));
    expect(tester.binding.hasScheduledFrame, isTrue, reason: '绘制完成后末端点持续脉搏');
    await mount(tester, chart, reduce: true);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    await mount(tester, chart);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await mount(tester, chart, ticking: false);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('磁贴无历史不绘假趋势，数据错误不伪装加载', (WidgetTester tester) async {
    await mount(
      tester,
      TileContent(
        type: RecordType.weight,
        state: TileValue(value: 4.2, unit: 'kg', occurredAt: DateTime(2026)),
        accent: Colors.orange,
      ),
    );
    expect(find.byType(WeightSparkline), findsNothing);
    await mount(
      tester,
      const TileContent(
        type: RecordType.weight,
        state: null,
        accent: Colors.orange,
        error: 'database failure',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('数据加载失败'), findsOneWidget);
    expect(find.textContaining('还没记过'), findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('磁贴长按预热在300ms下压，取消滚动手势后复位', (WidgetTester tester) async {
    await mount(
      tester,
      TileCard(
        tile: tile('weight'),
        accent: Colors.orange,
        editing: false,
        jiggle: const AlwaysStoppedAnimation<double>(0),
        displayData: TileDisplayData(
          state: TileValue(value: 4.2, unit: 'kg', occurredAt: DateTime(2026)),
        ),
      ),
    );
    final TestGesture gesture = await tester.startGesture(
      tester.getCenter(find.byType(TileCard)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    Transform transform = tester.widget<Transform>(
      find.byKey(const ValueKey<String>('tile-hold-warmup')),
    );
    expect(transform.transform.entry(1, 3), closeTo(1.8, 0.01));
    await gesture.moveBy(const Offset(0, 30));
    await tester.pumpAndSettle();
    transform = tester.widget<Transform>(
      find.byKey(const ValueKey<String>('tile-hold-warmup')),
    );
    expect(transform.transform.entry(1, 3), 0);
    await gesture.up();
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  test('一批布局与所有磁贴真实流全部就绪才提交，错误保留为错误', () async {
    final StreamController<List<Tile>> layout = StreamController<List<Tile>>();
    final StreamController<List<CatRecord>> weight =
        StreamController<List<CatRecord>>();
    final StreamController<List<CatRecord>> bath =
        StreamController<List<CatRecord>>();
    final StreamController<List<CatRecord>> history =
        StreamController<List<CatRecord>>();
    final StreamController<ReminderRule?> weightRule =
        StreamController<ReminderRule?>();
    final StreamController<ReminderRule?> bathRule =
        StreamController<ReminderRule?>();
    const TileKey weightKey = (catId: 'cat', type: RecordType.weight);
    const TileKey bathKey = (catId: 'cat', type: RecordType.bath);
    final ProviderContainer container = ProviderContainer(
      overrides: [
        tilesProvider('cat').overrideWith((Ref ref) => layout.stream),
        tileRecordsProvider(weightKey).overrideWith((Ref ref) => weight.stream),
        tileRecordsProvider(bathKey).overrideWith((Ref ref) => bath.stream),
        tileRuleProvider(
          weightKey,
        ).overrideWith((Ref ref) => weightRule.stream),
        tileRuleProvider(bathKey).overrideWith((Ref ref) => bathRule.stream),
        tileWeightTrendRecordsProvider(
          'cat',
        ).overrideWith((Ref ref) => history.stream),
      ],
    );
    final Completer<TileDisplayBatch> completed = Completer<TileDisplayBatch>();
    final Completer<Object> failed = Completer<Object>();
    final subscription = container.listen(tileDisplayBatchProvider('cat'), (
      _,
      AsyncValue<TileDisplayBatch> next,
    ) {
      if (next.hasValue && !completed.isCompleted) {
        completed.complete(next.requireValue);
      }
      if (next.hasError && !failed.isCompleted) failed.complete(next.error!);
    });
    addTearDown(() async {
      subscription.close();
      container.dispose();
      await Future.wait(<Future<void>>[
        layout.close(),
        weight.close(),
        bath.close(),
        history.close(),
        weightRule.close(),
        bathRule.close(),
      ]);
    });
    layout.add(<Tile>[tile('weight'), tile('bath')]);
    await container.read(tilesProvider('cat').future);
    await container.pump();
    // Reading the batch establishes the dependent stream subscriptions before
    // their first values are sent; no arbitrary event-loop sleeps are needed.
    container.read(tileDisplayBatchProvider('cat'));
    weight.add(<CatRecord>[record('a', 4.2, 100)]);
    bath.add(const <CatRecord>[]);
    weightRule.add(null);
    bathRule.add(null);
    await Future.wait<Object?>(<Future<Object?>>[
      container.read(tileRecordsProvider(weightKey).future),
      container.read(tileRecordsProvider(bathKey).future),
      container.read(tileRuleProvider(weightKey).future),
      container.read(tileRuleProvider(bathKey).future),
    ]);
    await container.pump();
    expect(container.read(tileDisplayBatchProvider('cat')).isLoading, isTrue);
    history.add(<CatRecord>[record('a', 4.2, 100), record('b', 4.0, 10)]);
    final TileDisplayBatch batch = await completed.future.timeout(
      const Duration(seconds: 5),
    );
    expect(batch.tiles, hasLength(2));
    expect(batch.byType['weight']!.state, isA<TileValue>());
    expect(batch.byType['bath']!.state, isA<TileEmpty>());
    expect(
      batch.byType['weight']!.weightTrend.map((WeightTrendPoint p) => p.value),
      <double>[4.0, 4.2],
    );
    bath.addError(StateError('read failed'), StackTrace.current);
    await failed.future.timeout(const Duration(seconds: 5));
    expect(container.read(tileDisplayBatchProvider('cat')).hasError, isTrue);
  });

  testWidgets('跨猫复用卡片时旧删除回调不影响新猫的可见状态', (WidgetTester tester) async {
    final Completer<bool> saved = Completer<bool>();
    int oldCalls = 0;
    TileCard card(Tile current, double value, Future<bool> Function() remove) =>
        TileCard(
          tile: current,
          accent: Colors.orange,
          editing: true,
          jiggle: const AlwaysStoppedAnimation<double>(0),
          onRemove: remove,
          displayData: TileDisplayData(
            state: TileValue(
              value: value,
              unit: 'kg',
              occurredAt: DateTime(2026),
            ),
          ),
        );
    await mount(
      tester,
      card(tile('weight'), 4.2, () {
        oldCalls++;
        return saved.future;
      }),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(oldCalls, 1);
    final Tile next = tile(
      'weight',
    ).copyWith(id: 'new-weight', catId: 'new-cat');
    await mount(tester, card(next, 8.2, () async => true));
    saved.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('8.2'), findsOneWidget);
    final RenderBox content = tester.renderObject<RenderBox>(
      find.byType(TileContent),
    );
    final RenderBox tileBox = tester.renderObject<RenderBox>(
      find.byType(TileCard),
    );
    expect(content.getTransformTo(tileBox).entry(0, 0), closeTo(1, 0.02));
    expect(oldCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('真实长按拖拽替换原卡片后，旧指针路由的移动和抬手不访问已销毁动画', (WidgetTester tester) async {
    int starts = 0;
    int releases = 0;
    final Widget card = TileCard(
      tile: tile('weight'),
      accent: Colors.orange,
      editing: false,
      jiggle: const AlwaysStoppedAnimation<double>(0),
      displayData: TileDisplayData(
        state: TileValue(value: 4.2, unit: 'kg', occurredAt: DateTime(2026)),
      ),
    );
    await mount(
      tester,
      LongPressDraggable<String>(
        data: 'weight',
        delay: kLongPressTimeout,
        onDragStarted: () => starts++,
        onDraggableCanceled: (Velocity velocity, Offset offset) => releases++,
        feedback: Material(
          child: SizedBox(width: 320, height: 112, child: card),
        ),
        childWhenDragging: const SizedBox(width: 320, height: 112),
        child: card,
      ),
    );
    final State<StatefulWidget> original = tester.state(find.byType(TileCard));
    final TestGesture gesture = await tester.startGesture(
      tester.getCenter(find.byType(TileCard)),
    );
    await tester.pump();
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    expect(starts, 1);
    expect(
      original.mounted,
      isFalse,
      reason: '真实Draggable已用childWhenDragging替换原卡片',
    );
    expect(find.byType(TileCard), findsOneWidget, reason: '反馈层有自己独立的卡片State');
    expect(tester.state(find.byType(TileCard)), isNot(same(original)));
    await gesture.moveBy(const Offset(25, 30));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(releases, 1);
    expect(find.byType(TileCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

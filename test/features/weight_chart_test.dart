import 'dart:ui' show SemanticsAction;

import 'package:cat_app/data/models/record_statistics.dart';
import 'package:cat_app/features/cat/widgets/weight_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('所有受控曲线点都位于相邻端点范围内，同时间点有限', () {
    final points = [
      const Offset(0, 0),
      const Offset(1, 100),
      const Offset(2, 1),
      const Offset(2, 40),
      const Offset(3, 35),
      const Offset(4, 35),
      const Offset(5, -3),
    ];
    final segments = buildTrendSegments(points);
    expect(segments, hasLength(points.length - 1));
    for (var i = 0; i < segments.length; i++) {
      for (var k = 0; k <= 50; k++) {
        final point = segments[i].at(k / 50);
        final low = points[i].dy < points[i + 1].dy
            ? points[i].dy
            : points[i + 1].dy;
        final high = points[i].dy > points[i + 1].dy
            ? points[i].dy
            : points[i + 1].dy;
        expect(point.dx.isFinite && point.dy.isFinite, isTrue);
        expect(point.dy, inInclusiveRange(low - 1e-9, high + 1e-9));
      }
    }
  });

  Future<void> pumpChart(
    WidgetTester tester,
    NumericStatistics stats, {
    VoidCallback? add,
    String label = '体重',
    String unit = 'kg',
    double textScale = 1,
    bool reduceMotion = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: reduceMotion,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(20),
            child: WeightChart(
              statistics: stats,
              accent: Colors.orange,
              onAddRecord: add ?? () {},
              label: label,
              unit: unit,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('无数据提供真实录入入口', (tester) async {
    var opened = false;
    await pumpChart(
      tester,
      const NumericStatistics(
        points: [],
        latest: null,
        previousDelta: null,
        minimum: null,
        maximum: null,
      ),
      add: () => opened = true,
    );
    await tester.tap(find.text('记录第一次体重'));
    expect(opened, isTrue);
    expect(find.text('还没有体重记录'), findsOneWidget);
    expect(find.byTooltip('上一条体重记录'), findsNothing);
    expect(find.byTooltip('下一条体重记录'), findsNothing);
  });

  testWidgets('单点保留真实时间和值，不伪造趋势', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await pumpChart(
        tester,
        NumericStatistics(
          points: [
            NumericPoint(
              recordId: 'one',
              occurredAt: DateTime(2026, 9, 8, 12, 30),
              value: 4.2,
            ),
          ],
          latest: 4.2,
          previousDelta: null,
          minimum: 4.2,
          maximum: 4.2,
        ),
      );
      expect(find.text('记下下一次，慢慢看见变化'), findsOneWidget);
      expect(find.textContaining('12:30'), findsOneWidget);
      expect(find.textContaining('2026 年 9 月 8 日'), findsOneWidget);
      final point = tester
          .getSemantics(find.bySemanticsLabel('体重历史数据点'))
          .getSemanticsData();
      expect(point.value, contains('第 1 条，共 1 条'));
      expect(point.value, contains('2026 年 9 月 8 日 12:30'));
      expect(point.value, contains('4.2 kg'));
      expect(point.hasAction(SemanticsAction.increase), isFalse);
      expect(point.hasAction(SemanticsAction.decrease), isFalse);
      expect(find.byTooltip('上一条体重记录'), findsNothing);
      expect(find.byTooltip('下一条体重记录'), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('同日多点具有文字摘要且可点选原始值', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpChart(
      tester,
      NumericStatistics(
        points: [
          NumericPoint(
            recordId: 'a',
            occurredAt: DateTime(2026, 9, 8, 8),
            value: 4.1,
          ),
          NumericPoint(
            recordId: 'b',
            occurredAt: DateTime(2026, 9, 8, 20),
            value: 4.2,
          ),
        ],
        latest: 4.2,
        previousDelta: .1,
        minimum: 4.1,
        maximum: 4.2,
      ),
    );
    expect(find.bySemanticsLabel(RegExp('2 条体重记录')), findsOneWidget);
    final canvas = find
        .descendant(
          of: find.byType(WeightChart),
          matching: find.byType(CustomPaint),
        )
        .first;
    await tester.tapAt(tester.getTopLeft(canvas) + const Offset(12, 140));
    await tester.pump();
    expect(find.textContaining('08:00'), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('读屏与前后按钮逐条选择同时间记录并守住首尾边界', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final at = DateTime(2026, 9, 8, 12, 30);
      await pumpChart(
        tester,
        _statistics([
          NumericPoint(
            recordId: 'first',
            occurredAt: DateTime(2026, 9, 7, 8, 15),
            value: 4.0,
          ),
          NumericPoint(recordId: 'second', occurredAt: at, value: 4.1),
          NumericPoint(recordId: 'last', occurredAt: at, value: 4.2),
        ]),
      );
      final selection = find.bySemanticsLabel('体重历史数据点');
      final previous = find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == '上一条体重记录',
      );
      final next = find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == '下一条体重记录',
      );
      var node = tester.getSemantics(selection);
      var data = node.getSemanticsData();
      expect(data.value, contains('第 3 条，共 3 条'));
      expect(data.value, contains('2026 年 9 月 8 日 12:30'));
      expect(data.value, contains('4.2 kg'));
      expect(data.hasAction(SemanticsAction.increase), isFalse);
      expect(data.hasAction(SemanticsAction.decrease), isTrue);
      expect(tester.widget<IconButton>(next).onPressed, isNull);
      expect(tester.getSize(previous).width, greaterThanOrEqualTo(44));
      expect(tester.getSize(previous).height, greaterThanOrEqualTo(44));
      expect(tester.getSize(next).width, greaterThanOrEqualTo(44));
      expect(tester.getSize(next).height, greaterThanOrEqualTo(44));

      node.owner!.performAction(node.id, SemanticsAction.decrease);
      await tester.pump();
      node = tester.getSemantics(selection);
      data = node.getSemanticsData();
      expect(data.value, contains('第 2 条，共 3 条'));
      expect(data.value, contains('4.1 kg'));
      expect(data.decreasedValue, contains('2026 年 9 月 7 日 08:15'));
      expect(data.increasedValue, contains('4.2 kg'));
      node.owner!.performAction(node.id, SemanticsAction.increase);
      await tester.pump();
      expect(tester.getSemantics(selection).value, contains('第 3 条'));

      await tester.tap(previous);
      await tester.pump();
      await tester.tap(previous);
      await tester.pump();
      data = tester.getSemantics(selection).getSemanticsData();
      expect(data.value, contains('第 1 条，共 3 条'));
      expect(data.value, contains('2026 年 9 月 7 日 08:15'));
      expect(data.hasAction(SemanticsAction.decrease), isFalse);
      expect(tester.widget<IconButton>(previous).onPressed, isNull);
      await tester.tap(next);
      await tester.pump();
      expect(tester.getSemantics(selection).value, contains('第 2 条'));
      expect(
        find.bySemanticsLabel(RegExp('3 条体重记录，最新 4.2 kg')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('范围更新移除选中记录后回到新范围最新点并保留正确单位', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final old = [
        NumericPoint(
          recordId: 'old',
          occurredAt: DateTime(2026, 7, 1),
          value: 38.0,
        ),
        NumericPoint(
          recordId: 'recent',
          occurredAt: DateTime(2026, 9, 8, 9, 20),
          value: 38.2,
        ),
      ];
      await pumpChart(tester, _statistics(old), label: '体温', unit: '℃');
      await tester.tap(find.byTooltip('上一条体温记录'));
      await tester.pump();
      expect(
        tester.getSemantics(find.bySemanticsLabel('体温历史数据点')).value,
        contains('2026 年 7 月 1 日'),
      );
      await pumpChart(tester, _statistics([old.last]), label: '体温', unit: '℃');
      final data = tester
          .getSemantics(find.bySemanticsLabel('体温历史数据点'))
          .getSemanticsData();
      expect(data.value, contains('第 1 条，共 1 条'));
      expect(data.value, contains('2026 年 9 月 8 日 09:20'));
      expect(data.value, contains('38.2 ℃'));
      expect(data.hasAction(SemanticsAction.increase), isFalse);
      expect(data.hasAction(SemanticsAction.decrease), isFalse);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('上万原始点仍只有固定数量语义节点且可选择相邻原始点', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final points = List.generate(10000, (index) {
        return NumericPoint(
          recordId: 'point-$index',
          occurredAt: DateTime(2026, 9, 8, 0, index),
          value: 4.0 + index / 10000,
        );
      });
      await pumpChart(tester, _statistics(points.take(3).toList()));
      final smallTreeCount = _semanticsNodeCount(
        tester.getSemantics(find.byType(WeightChart)),
      );
      await pumpChart(tester, _statistics(points), reduceMotion: true);
      expect(
        _semanticsNodeCount(tester.getSemantics(find.byType(WeightChart))),
        smallTreeCount,
      );
      final selection = find.bySemanticsLabel('体重历史数据点');
      final node = tester.getSemantics(selection);
      expect(node.value, contains('第 10000 条，共 10000 条'));
      node.owner!.performAction(node.id, SemanticsAction.decrease);
      await tester.pump();
      expect(
        tester.getSemantics(selection).value,
        contains('第 9999 条，共 10000 条'),
      );
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('窄屏大字体下数据点按钮与完整时间可以换行且减弱动画可操作', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpChart(
      tester,
      _statistics([
        NumericPoint(
          recordId: 'first',
          occurredAt: DateTime(2026, 9, 7, 8, 15),
          value: 4.0,
        ),
        NumericPoint(
          recordId: 'last',
          occurredAt: DateTime(2026, 9, 8, 12, 30),
          value: 4.2,
        ),
      ]),
      textScale: 2,
      reduceMotion: true,
    );
    await tester.tap(find.byTooltip('上一条体重记录'));
    await tester.pump();
    expect(find.textContaining('2026 年 9 月 7 日 08:15'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

NumericStatistics _statistics(List<NumericPoint> points) => NumericStatistics(
  points: points,
  latest: points.last.value,
  previousDelta: points.length < 2
      ? null
      : points.last.value - points[points.length - 2].value,
  minimum: points.map((point) => point.value).reduce((a, b) => a < b ? a : b),
  maximum: points.map((point) => point.value).reduce((a, b) => a > b ? a : b),
);

int _semanticsNodeCount(SemanticsNode node) {
  var count = 1;
  node.visitChildren((child) {
    count += _semanticsNodeCount(child);
    return true;
  });
  return count;
}

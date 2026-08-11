import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/models/tile_state.dart';
import 'package:cat_app/features/home/widgets/tile_content.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final DateTime now = DateTime(2026, 7, 31, 10, 0);

  Future<void> pumpTile(
    WidgetTester tester, {
    required RecordType type,
    required TileState? state,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 200,
            height: 120,
            child: TileContent(
              type: type,
              state: state,
              accent: const Color(0xFFE8A87C),
            ),
          ),
        ),
      ),
    );
    // 只 pump 不 settle：逾期磁贴有无限循环的呼吸动画，
    // pumpAndSettle 会一直等它停下来而超时。
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('类型名总是显示', (WidgetTester tester) async {
    await pumpTile(
      tester,
      type: RecordType.weight,
      state: const TileEmpty(),
    );
    expect(find.text('体重'), findsOneWidget);
  });

  testWidgets('空态显示「还没记过」而非假数据', (WidgetTester tester) async {
    await pumpTile(
      tester,
      type: RecordType.dewormInternal,
      state: const TileEmpty(),
    );
    expect(find.textContaining('还没记过'), findsOneWidget);
    expect(find.textContaining('天'), findsNothing);
  });

  testWidgets('加载中显示骨架，不显示任何数字', (WidgetTester tester) async {
    await pumpTile(tester, type: RecordType.weight, state: null);
    expect(find.textContaining('kg'), findsNothing);
    expect(find.textContaining('还没记过'), findsNothing);
  });

  testWidgets('数值型显示数值、单位与上涨趋势', (WidgetTester tester) async {
    await pumpTile(
      tester,
      type: RecordType.weight,
      state: TileValue(
        value: 4.2,
        unit: 'kg',
        occurredAt: now,
        delta: 0.1,
      ),
    );

    expect(find.text('4.2'), findsOneWidget);
    expect(find.text('kg'), findsOneWidget);
    expect(find.text('+0.1'), findsOneWidget);
    expect(find.byIcon(Icons.trending_up), findsOneWidget);
  });

  testWidgets('体重下降显示下行箭头与负数', (WidgetTester tester) async {
    await pumpTile(
      tester,
      type: RecordType.weight,
      state: TileValue(
        value: 4.0,
        unit: 'kg',
        occurredAt: now,
        delta: -0.5,
      ),
    );
    expect(find.text('-0.5'), findsOneWidget);
    expect(find.byIcon(Icons.trending_down), findsOneWidget);
  });

  testWidgets('delta 极小时不显示趋势，避免噪音', (WidgetTester tester) async {
    await pumpTile(
      tester,
      type: RecordType.weight,
      state: TileValue(
        value: 4.2,
        unit: 'kg',
        occurredAt: now,
        delta: 0.01,
      ),
    );
    expect(find.byIcon(Icons.trending_up), findsNothing);
  });

  testWidgets('elapsed 型显示「N 天前」', (WidgetTester tester) async {
    await pumpTile(
      tester,
      type: RecordType.bath,
      state: TileElapsed(
        daysSince: 12,
        occurredAt: DateTime.now().subtract(const Duration(days: 12)),
      ),
    );
    expect(find.text('12 天前'), findsOneWidget);
  });

  testWidgets('倒计时显示剩余天数与进度环', (WidgetTester tester) async {
    await pumpTile(
      tester,
      type: RecordType.dewormInternal,
      state: TileCountdown(
        daysRemaining: 3,
        progress: 0.87,
        dueAt: now.add(const Duration(days: 3)),
      ),
    );
    expect(find.text('还有 3 天'), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
  });

  testWidgets('逾期显示逾期天数', (WidgetTester tester) async {
    await pumpTile(
      tester,
      type: RecordType.vaccine,
      state: TileCountdown(
        daysRemaining: -5,
        progress: 1,
        dueAt: now.subtract(const Duration(days: 5)),
      ),
    );
    expect(find.text('逾期 5 天'), findsOneWidget);
  });
}

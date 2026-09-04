import 'package:cat_app/core/theme/motion.dart';
import 'package:cat_app/features/home/widgets/slot_transition.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 取出被 SlotTransition 定位的子节点当前的实际矩形。
Rect childRect(WidgetTester tester) =>
    tester.getRect(find.byKey(const ValueKey<String>('child')));

Widget harness(Rect rect, {Rect? from, bool reduceMotion = false}) => MaterialApp(
      home: Stack(
        children: <Widget>[
          SlotTransition(
            rect: rect,
            from: from,
            reduceMotion: reduceMotion,
            child: const ColoredBox(
              key: ValueKey<String>('child'),
              color: Color(0xFF000000),
            ),
          ),
        ],
      ),
    );

void main() {
  testWidgets('首帧直接吸附到目标位置，不播入场动画', (WidgetTester tester) async {
    await tester.pumpWidget(harness(const Rect.fromLTWH(10, 20, 100, 50)));
    expect(childRect(tester), const Rect.fromLTWH(10, 20, 100, 50));
  });

  testWidgets('rect 变化时补间过去，中途位置既不是起点也不是终点',
      (WidgetTester tester) async {
    await tester.pumpWidget(harness(const Rect.fromLTWH(0, 0, 100, 50)));
    await tester.pumpWidget(harness(const Rect.fromLTWH(0, 200, 100, 50)));

    await tester.pump(const Duration(milliseconds: 60));
    final double midway = childRect(tester).top;
    expect(midway, greaterThan(0));
    expect(midway, lessThan(200));

    await tester.pumpAndSettle();
    expect(childRect(tester), const Rect.fromLTWH(0, 200, 100, 50));
  });

  testWidgets('from 给定时从该位置弹回目标位置', (WidgetTester tester) async {
    await tester.pumpWidget(harness(
      const Rect.fromLTWH(0, 0, 100, 50),
      from: const Rect.fromLTWH(150, 300, 100, 50),
    ));

    // 首帧就在 from 上，之后才弹向 rect。
    expect(childRect(tester).left, 150);

    await tester.pumpAndSettle();
    expect(childRect(tester), const Rect.fromLTWH(0, 0, 100, 50));
  });

  testWidgets('reduceMotion 为真时 micro 之后就到位', (WidgetTester tester) async {
    await tester.pumpWidget(harness(
      const Rect.fromLTWH(0, 0, 100, 50),
      reduceMotion: true,
    ));
    await tester.pumpWidget(harness(
      const Rect.fromLTWH(0, 200, 100, 50),
      reduceMotion: true,
    ));

    await tester.pump(AppDurations.micro);
    expect(childRect(tester).top, 200);
  });
}

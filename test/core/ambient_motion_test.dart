import 'package:cat_app/core/widgets/overdue_pulse.dart';
import 'package:cat_app/core/widgets/sleeping_cat_illustration.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> mount(
    WidgetTester tester, {
    required bool reduceMotion,
    bool overdue = true,
    bool tickersEnabled = true,
  }) => tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: TickerMode(
          enabled: tickersEnabled,
          child: Scaffold(
            body: Column(
              children: [
                const SleepingCatIllustration(),
                OverduePulse(
                  color: Colors.red,
                  active: overdue,
                  child: const ListTile(
                    title: Text('洗澡'),
                    subtitle: Text('已逾期 2 天'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  List<AnimationController> controllers(WidgetTester tester) {
    // The private painter already exposes its animation, so no production
    // testing API is needed to distinguish a stopped controller from muting.
    final dynamic catPainter = tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byType(SleepingCatIllustration),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter;
    final pulseBuilder = tester.widget<AnimatedBuilder>(
      find.descendant(
        of: find.byType(OverduePulse),
        matching: find.byType(AnimatedBuilder),
      ),
    );
    return [
      catPainter.animation as AnimationController,
      pulseBuilder.animation as AnimationController,
    ];
  }

  testWidgets('系统减弱动画时氛围完全静止，内容仍可读且不改变布局', (tester) async {
    await mount(tester, reduceMotion: true);
    await tester.pumpAndSettle();
    final before = tester.getSize(find.byType(SleepingCatIllustration));
    expect(controllers(tester).map((c) => c.isAnimating), everyElement(isFalse));
    expect(find.text('已逾期 2 天'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(seconds: 5));
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.getSize(find.byType(SleepingCatIllustration)), before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('运行中切换减弱动画会停止循环，重新开启可以恢复', (tester) async {
    await mount(tester, reduceMotion: false);
    await tester.pump(const Duration(milliseconds: 400));
    final animations = controllers(tester);
    expect(animations.map((c) => c.isAnimating), everyElement(isTrue));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await mount(tester, reduceMotion: true);
    await tester.pumpAndSettle();
    expect(animations.map((c) => c.isAnimating), everyElement(isFalse));
    expect(animations.map((c) => c.value), everyElement(0));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await mount(tester, reduceMotion: false);
    await tester.pump(const Duration(milliseconds: 400));
    final restored = controllers(tester);
    for (var index = 0; index < animations.length; index++) {
      expect(restored[index], same(animations[index]));
      expect(animations[index].isAnimating, isTrue);
    }
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('TickerMode 关闭会停止控制器，同实例恢复时继续原有相位', (tester) async {
    await mount(tester, reduceMotion: false);
    await tester.pump(const Duration(milliseconds: 400));
    final catState = tester.state(find.byType(SleepingCatIllustration));
    final pulseState = tester.state(find.byType(OverduePulse));
    final animations = controllers(tester);
    final values = animations.map((c) => c.value).toList();
    expect(animations.map((c) => c.isAnimating), everyElement(isTrue));
    expect(values, everyElement(greaterThan(0)));

    await mount(tester, reduceMotion: false, tickersEnabled: false);
    expect(animations.map((c) => c.isAnimating), everyElement(isFalse));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    expect(animations.map((c) => c.value), values);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(find.text('已逾期 2 天'), findsOneWidget);

    await mount(tester, reduceMotion: false);
    expect(tester.state(find.byType(SleepingCatIllustration)), same(catState));
    expect(tester.state(find.byType(OverduePulse)), same(pulseState));
    final restored = controllers(tester);
    for (var index = 0; index < animations.length; index++) {
      expect(restored[index], same(animations[index]));
      expect(animations[index].isAnimating, isTrue);
      expect(animations[index].value, values[index]);
    }
    await tester.pump(const Duration(milliseconds: 200));
    for (var index = 0; index < animations.length; index++) {
      expect(animations[index].value, greaterThan(values[index]));
    }
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('TickerMode 恢复时仍遵守系统减弱动画设置', (tester) async {
    await mount(tester, reduceMotion: true, tickersEnabled: false);
    final animations = controllers(tester);
    expect(animations.map((c) => c.isAnimating), everyElement(isFalse));

    await mount(tester, reduceMotion: true);
    await tester.pumpAndSettle();
    expect(animations.map((c) => c.isAnimating), everyElement(isFalse));
    expect(animations.map((c) => c.value), everyElement(0));
    expect(tester.binding.hasScheduledFrame, isFalse);

    await mount(tester, reduceMotion: false);
    expect(animations.map((c) => c.isAnimating), everyElement(isTrue));
    await tester.pump(const Duration(milliseconds: 200));
    expect(animations.map((c) => c.value), everyElement(greaterThan(0)));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('没有逾期的待办不启动呼吸且保留ListTile的Material', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: OverduePulse(
            active: false,
            color: Colors.red,
            child: ListTile(title: Text('今天到期')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('今天到期'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });
}

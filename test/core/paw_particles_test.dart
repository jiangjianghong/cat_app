import 'package:cat_app/core/widgets/paw_particles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('爪印仅播放一次且结束后释放活动帧', (tester) async {
    int completed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 220,
          height: 220,
          child: PawParticles(onCompleted: () => completed++),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump(const Duration(milliseconds: 450));
    expect(completed, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(completed, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('减弱动画中途启用会立刻清空粒子并完成，卸载无残留', (tester) async {
    final ValueNotifier<bool> reduce = ValueNotifier(false);
    addTearDown(reduce.dispose);
    int completed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<bool>(
          valueListenable: reduce,
          builder: (BuildContext context, bool value, Widget? child) =>
              MediaQuery(
                data: MediaQueryData(disableAnimations: value),
                child: SizedBox(
                  width: 220,
                  height: 220,
                  child: PawParticles(onCompleted: () => completed++),
                ),
              ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 80));
    reduce.value = true;
    await tester.pump();
    expect(completed, 1);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    final CustomPaint paint = tester.widget(
      find.descendant(
        of: find.byType(PawParticles),
        matching: find.byType(CustomPaint),
      ),
    );
    expect(paint.painter, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('TickerMode隐藏粒子时不调度帧', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: TickerMode(
          enabled: false,
          child: SizedBox(width: 220, height: 220, child: PawParticles()),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('来源页面禁用ticker时停止独立overlay中的粒子', (tester) async {
    final ValueNotifier<TickerModeData> source = ValueNotifier(
      TickerModeData.fallback,
    );
    addTearDown(source.dispose);
    int completed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 220,
          height: 220,
          child: PawParticles(
            sourceTickerMode: source,
            onCompleted: () => completed++,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 80));
    source.value = const TickerModeData(enabled: false, forceFrames: false);
    await tester.pump();
    expect(completed, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(seconds: 1));
    expect(completed, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('来源页面失去活动状态时在下一帧取消粒子', (tester) async {
    bool active = true;
    int completed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          width: 220,
          height: 220,
          child: PawParticles(
            isActive: () => active,
            onCompleted: () => completed++,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 80));
    active = false;
    await tester.pump(const Duration(milliseconds: 16));
    expect(completed, 1);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });
}

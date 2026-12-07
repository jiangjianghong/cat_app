import 'dart:ui' as ui;

import 'package:cat_app/core/utils/haptics.dart';
import 'package:cat_app/core/widgets/wheel_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_haptics.dart';

void main() {
  testWidgets('每格按距中心连续衰减和放大，保留单次圆柱透视绘制', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: WheelPicker(
              values: const <String>['0', '1', '2', '3', '4'],
              value: 2,
              label: '测试',
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    final ListWheelScrollView wheel = tester.widget(
      find.byType(ListWheelScrollView),
    );
    expect(wheel.diameterRatio, 1.6);
    expect(wheel.perspective, 0.004);
    expect(wheel.useMagnifier, isFalse);
    final BuildContext context = tester.element(find.byType(WheelPicker));
    Transform at(int index) {
      final AnimatedBuilder item =
          wheel.childDelegate.build(context, index)! as AnimatedBuilder;
      return item.builder(context, item.child) as Transform;
    }

    TextStyle styleAt(int index) {
      // DefaultTextStyle.merge defers its inherited-style lookup to a Builder.
      final Builder inheritedStyle = at(index).child! as Builder;
      return (inheritedStyle.builder(context) as DefaultTextStyle).style;
    }

    expect(styleAt(2).color!.a, 1);
    expect(styleAt(3).color!.a, closeTo(0.675, 0.001));
    expect(styleAt(4).color!.a, closeTo(0.35, 0.001));
    expect(styleAt(2).fontSize, 20);
    expect(at(2).transform.entry(0, 0), closeTo(1.25, 0.001));
    expect(at(3).transform.entry(0, 0), closeTo(0.9, 0.001));
    expect(at(4).transform.entry(0, 0), closeTo(0.8, 0.001));
    (wheel.controller! as FixedExtentScrollController).jumpTo(2.5 * 42);
    await tester.pump();
    expect(styleAt(2).color!.a, closeTo(styleAt(3).color!.a, 0.001));
    expect(styleAt(2).color!.a, closeTo(0.8375, 0.001));
    expect(at(2).transform.entry(0, 0), closeTo(1.075, 0.001));
    expect(tester.takeException(), isNull);
  });

  testWidgets('中心选中的4和0实际绘制文字像素，滚动后仍可见', (tester) async {
    const Color accent = Color(0xFF315EB2);
    final List<GlobalKey> boundaries = <GlobalKey>[GlobalKey(), GlobalKey()];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: accent,
            ).copyWith(primary: accent, surface: Colors.white),
          ),
          home: Scaffold(
            body: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  for (int i = 0; i < boundaries.length; i++)
                    RepaintBoundary(
                      key: boundaries[i],
                      child: WheelPicker(
                        values: List<String>.generate(10, (int i) => '$i'),
                        value: i == 0 ? 4 : 0,
                        label: '数字$i',
                        onChanged: (_) {},
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> expectCenterInk(GlobalKey key) async {
      final RenderRepaintBoundary boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final int inkPixels = (await tester.runAsync<int>(() async {
        final ui.Image image = await boundary.toImage(pixelRatio: 1);
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        int inkPixels = 0;
        // Only inspect the middle of the selection capsule. The low-alpha
        // background and the paw icons at both edges cannot satisfy this test.
        for (int y = 48; y < 80; y++) {
          for (int x = 18; x < 46; x++) {
            final int pixel = (y * image.width + x) * 4;
            if ((data.getUint8(pixel) - 49).abs() < 20 &&
                (data.getUint8(pixel + 1) - 94).abs() < 20 &&
                (data.getUint8(pixel + 2) - 178).abs() < 20 &&
                data.getUint8(pixel + 3) > 230) {
              inkPixels++;
            }
          }
        }
        image.dispose();
        return inkPixels;
      }))!;
      expect(inkPixels, greaterThan(20), reason: '中心数字必须实际画出，不能只有背景和边缘爪印');
    }

    for (final GlobalKey key in boundaries) {
      await expectCenterInk(key);
    }
    final List<ListWheelScrollView> wheels = tester
        .widgetList<ListWheelScrollView>(find.byType(ListWheelScrollView))
        .toList();
    for (final ListWheelScrollView wheel in wheels) {
      final FixedExtentScrollController controller =
          wheel.controller! as FixedExtentScrollController;
      controller.jumpToItem(controller.selectedItem + 10);
    }
    await tester.pump();
    for (final GlobalKey key in boundaries) {
      await expectCenterInk(key);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('循环滚动的父级回写不跳回首圈，外部选值不额外触觉', (tester) async {
    final FakeHaptics haptics = FakeHaptics();
    int selected = 0;
    late StateSetter change;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [hapticsProvider.overrideWithValue(haptics)],
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                change = setState;
                return WheelPicker(
                  values: const <String>['0', '1', '2', '3', '4'],
                  value: selected,
                  label: '测试',
                  onChanged: (int index) => setState(() => selected = index),
                );
              },
            ),
          ),
        ),
      ),
    );
    final FixedExtentScrollController controller =
        tester
                .widget<ListWheelScrollView>(find.byType(ListWheelScrollView))
                .controller!
            as FixedExtentScrollController;
    controller.jumpToItem(7);
    await tester.pump();
    await tester.pump();
    expect(selected, 2);
    expect(controller.selectedItem, 7);
    expect(haptics.clicks, 1);
    change(() => selected = 4);
    await tester.pump();
    await tester.pump();
    expect(controller.selectedItem, 9);
    expect(haptics.clicks, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('滚筒从 hapticsProvider 取触觉，每滚过一格触发一次', (WidgetTester tester) async {
    final FakeHaptics haptics = FakeHaptics();
    int selected = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [hapticsProvider.overrideWithValue(haptics)],
        child: MaterialApp(
          home: Scaffold(
            body: WheelPicker(
              values: const <String>['0', '1', '2', '3', '4'],
              value: 0,
              label: '测试',
              onChanged: (int index) => selected = index,
            ),
          ),
        ),
      ),
    );

    await tester.drag(find.byType(WheelPicker), const Offset(0, -42));
    await tester.pumpAndSettle();

    expect(selected, isNot(0), reason: '滚筒确实滚动了一格');
    expect(haptics.clicks, greaterThan(0), reason: '每滚过一格要有触觉反馈');
  });

  testWidgets('Windows 鼠标滚轮单次滚动只步进一个数字，不跳过中间数字', (
    WidgetTester tester,
  ) async {
    int selected = 2;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (BuildContext context, StateSetter setState) =>
                    WheelPicker(
                      values: List<String>.generate(10, (int i) => '$i'),
                      value: selected,
                      label: '日期',
                      onChanged: (int index) =>
                          setState(() => selected = index),
                    ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final Offset center = tester.getCenter(find.byType(WheelPicker));

    // Windows 鼠标滚轮每格默认派发 100px 纵向偏移（远大于 42px 单格高度）。
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: center,
        kind: PointerDeviceKind.mouse,
        scrollDelta: const Offset(0, 100),
      ),
    );
    await tester.pumpAndSettle();
    expect(selected, 3, reason: '向下滚一格应从 2 到 3，不能跳过 3 直接到 4');

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: center,
        kind: PointerDeviceKind.mouse,
        scrollDelta: const Offset(0, -100),
      ),
    );
    await tester.pumpAndSettle();
    expect(selected, 2, reason: '向上滚一格应准确回到 2');

    // 连续快速向下滚三格应准确推进 3 格（2 -> 5）。
    for (int i = 0; i < 3; i++) {
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: center,
          kind: PointerDeviceKind.mouse,
          scrollDelta: const Offset(0, 100),
        ),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(selected, 5);
    expect(tester.takeException(), isNull);
  });
}

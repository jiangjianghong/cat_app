import 'package:cat_app/core/utils/haptics.dart';
import 'package:cat_app/core/widgets/wheel_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeHaptics implements Haptics {
  int clicks = 0;

  @override
  Future<void> selectionClick() async => clicks++;
}

void main() {
  testWidgets('没有显式传 haptics 时，滚筒从 hapticsProvider 取并每格触发一次',
      (WidgetTester tester) async {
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
}

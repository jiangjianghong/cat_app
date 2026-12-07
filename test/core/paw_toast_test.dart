import 'package:cat_app/core/widgets/paw_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpToast(
    WidgetTester tester, {
    bool reduceMotion = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPawToast(context, '先移除一个'),
              child: const Text('提示'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('提示'));
    await tester.pump();
  }

  testWidgets('猫爪胶囊从底部进入，三秒后滑出并移除', (tester) async {
    await pumpToast(tester);
    final capsule = find.byKey(const ValueKey('paw-toast'));
    final entryY = tester.getCenter(capsule).dy;
    expect(find.byIcon(Icons.pets), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.getCenter(capsule).dy, lessThan(entryY));
    await tester.pump(const Duration(milliseconds: 2300));
    expect(find.text('先移除一个'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 120));
    final exitY = tester.getCenter(capsule).dy;
    expect(exitY, greaterThan(entryY - 56));
    await tester.pump(const Duration(milliseconds: 150));
    expect(capsule, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('减弱动画直接展示胶囊，三秒后直接关闭', (tester) async {
    await pumpToast(tester, reduceMotion: true);
    final capsule = find.byKey(const ValueKey('paw-toast'));
    final y = tester.getCenter(capsule).dy;
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getCenter(capsule).dy, y);
    await tester.pump(const Duration(milliseconds: 2900));
    expect(capsule, findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('页面卸载会取消胶囊计时器和动画', (tester) async {
    await pumpToast(tester);
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
    expect(tester.binding.transientCallbackCount, 0);
  });
}

import 'dart:async';

import 'package:cat_app/core/widgets/ambient_backdrop.dart';
import 'package:cat_app/core/widgets/cat_refresh_indicator.dart';
import 'package:cat_app/core/widgets/startup_reveal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget host(Widget child, {bool reduce = false, bool ticking = true}) =>
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: TickerMode(
            enabled: ticking,
            child: Scaffold(body: child),
          ),
        ),
      );

  testWidgets('背景循环在减弱动画和离屏时停止，恢复后继续', (tester) async {
    const backdrop = AmbientBackdrop(color: Colors.orange);
    await tester.pumpWidget(host(backdrop));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpWidget(host(backdrop, reduce: true));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(host(backdrop, ticking: false));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(host(backdrop));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('启动揭幕不推迟路由挂载且只播放一次', (tester) async {
    var taps = 0;
    final child = TextButton(onPressed: () => taps++, child: const Text('首页'));
    await tester.pumpWidget(host(StartupReveal(child: child)));
    expect(find.byKey(const ValueKey('startup-paws')), findsOneWidget);
    await tester.tap(find.text('首页'));
    expect(taps, 1);
    await tester.pump(const Duration(milliseconds: 950));
    expect(find.byKey(const ValueKey('startup-paws')), findsNothing);
    await tester.pumpWidget(host(StartupReveal(child: child)));
    expect(find.byKey(const ValueKey('startup-paws')), findsNothing);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('启动中启用减弱动画会立即揭幕且不再等待', (tester) async {
    const reveal = StartupReveal(child: Text('档案'));
    await tester.pumpWidget(host(reveal));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(host(reveal, reduce: true));
    await tester.pumpAndSettle();
    expect(find.text('档案'), findsOneWidget);
    expect(find.byKey(const ValueKey('startup-paws')), findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('下拉取消不读取，达到阈值仅刷新一次且完成后停止动画', (tester) async {
    var reads = 0;
    final completer = Completer<void>();
    await tester.pumpWidget(
      host(
        CatRefreshIndicator(
          onRefresh: () {
            reads++;
            return completer.future;
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: const [SizedBox(height: 80, child: Text('本地记录'))],
          ),
        ),
      ),
    );
    await tester.drag(find.text('本地记录'), const Offset(0, 25));
    await tester.pumpAndSettle();
    expect(reads, 0);
    await tester.drag(find.text('本地记录'), const Offset(0, 420));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(reads, 1);
    await tester.pump(const Duration(milliseconds: 240));
    expect(
      find.bySemanticsLabel('正在刷新'),
      findsOneWidget,
      reason: tester
          .widgetList<Semantics>(find.byType(Semantics))
          .map((s) => s.properties.label)
          .toList()
          .toString(),
    );
    await tester.drag(find.text('本地记录'), const Offset(0, 420));
    await tester.pump(const Duration(milliseconds: 300));
    expect(reads, 1);
    completer.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('编辑态关闭下拉刷新，减弱动画时刷新不启动猫咪循环', (tester) async {
    var reads = 0;
    final completer = Completer<void>();
    Widget refresh(bool enabled) => CatRefreshIndicator(
      enabled: enabled,
      onRefresh: () {
        reads++;
        return completer.future;
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [SizedBox(height: 80, child: Text('本地记录'))],
      ),
    );
    await tester.pumpWidget(host(refresh(false), reduce: true));
    await tester.drag(find.text('本地记录'), const Offset(0, 420));
    await tester.pumpAndSettle();
    expect(reads, 0);
    await tester.pumpWidget(host(refresh(true), reduce: true));
    await tester.drag(find.text('本地记录'), const Offset(0, 420));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(reads, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
    completer.complete();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

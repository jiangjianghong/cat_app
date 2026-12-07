import 'dart:async';

import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/models/reminder_schedule.dart';
import 'package:cat_app/features/record/record_sheet.dart';
import 'package:cat_app/features/reminders/reminder_providers.dart';
import 'package:cat_app/features/reminders/reminder_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  final now = DateTime(2026, 11, 30, 12);

  ReminderScheduleEntry entry(
    RecordType type, {
    String catId = 'cat-a',
    int interval = 10,
    int advance = 3,
    DateTime? latest,
  }) => ReminderScheduleEntry(
    catId: catId,
    catName: catId == 'cat-a' ? '花花' : '另一只猫',
    ruleId: '$catId-${type.storageKey}',
    type: type,
    intervalDays: interval,
    advanceDays: advance,
    latestOccurredAt: latest,
  );

  Future<void> flush(WidgetTester tester) async {
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> mount(
    WidgetTester tester, {
    List<ReminderScheduleEntry> entries = const [],
    Stream<List<ReminderScheduleEntry>> Function(Ref ref)? stream,
    double textScale = 1,
  }) async {
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        reminderClockProvider.overrideWithValue(now),
        reminderScheduleProvider.overrideWith(
          stream ?? (_) => Stream.value(entries),
        ),
      ],
    );
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            body: SingleChildScrollView(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: ReminderSummary(catId: 'cat-a'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/reminders',
          builder: (_, _) => const Scaffold(body: Text('提醒管理页面')),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: true,
            ),
            child: child!,
          ),
        ),
      ),
    );
    await flush(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      router.dispose();
      container.dispose();
    });
  }

  testWidgets('只展示本猫的前三项到期待办，并显示剩余数量', (tester) async {
    await mount(
      tester,
      entries: [
        entry(RecordType.brushing, latest: DateTime(2026, 11, 23)),
        entry(RecordType.earCleaning, latest: DateTime(2026, 11, 22)),
        entry(RecordType.nailTrim, latest: DateTime(2026, 11, 20)),
        entry(RecordType.bath, latest: DateTime(2026, 11, 15)),
        entry(RecordType.foodChange, latest: DateTime(2026, 11, 26)),
        entry(
          RecordType.dewormInternal,
          catId: 'cat-b',
          latest: DateTime(2026, 11, 1),
        ),
        entry(RecordType.weight, latest: DateTime(2026, 11, 1)),
      ],
    );
    expect(find.text('洗澡'), findsOneWidget);
    expect(find.text('剪指甲'), findsOneWidget);
    expect(find.text('清耳'), findsOneWidget);
    expect(find.text('梳毛'), findsNothing);
    expect(find.text('添粮 / 换粮'), findsNothing);
    expect(find.text('体内驱虫'), findsNothing);
    expect(find.text('体重'), findsNothing);
    expect(find.textContaining('已逾期 5 天'), findsOneWidget);
    expect(find.textContaining('今天到期'), findsOneWidget);
    expect(find.textContaining('还有 2 天到期'), findsOneWidget);
    expect(find.textContaining('还有 1 项待办'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('洗澡')).dy,
      lessThan(tester.getTopLeft(find.text('剪指甲')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('点击待办打开本猫正确类型的录入，记录流更新后待办消失', (tester) async {
    final stream = StreamController<List<ReminderScheduleEntry>>();
    addTearDown(stream.close);
    await mount(tester, stream: (_) => stream.stream);
    stream.add([entry(RecordType.bath, latest: DateTime(2026, 11, 20))]);
    await flush(tester);
    await tester.tap(find.text('洗澡'));
    await flush(tester);
    final sheet = tester.widget<RecordSheet>(find.byType(RecordSheet));
    expect(sheet.catId, 'cat-a');
    expect(sheet.type, RecordType.bath);
    Navigator.of(tester.element(find.byType(RecordSheet))).pop();
    await flush(tester);
    stream.add([entry(RecordType.bath, latest: now)]);
    await flush(tester);
    expect(find.byType(ListTile), findsNothing);
    expect(find.text('下一项：洗澡，还有 10 天到期'), findsOneWidget);
    expect(find.text('管理提醒'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('没有待办时显示下一到期项，并可进入管理提醒', (tester) async {
    await mount(
      tester,
      entries: [
        entry(RecordType.bath, latest: DateTime(2026, 11, 28)),
        entry(RecordType.foodChange, latest: DateTime(2026, 11, 26)),
      ],
    );
    expect(find.byType(ListTile), findsNothing);
    expect(find.text('下一项：添粮 / 换粮，还有 6 天到期'), findsOneWidget);
    await tester.tap(find.text('管理提醒'));
    await flush(tester);
    expect(find.text('提醒管理页面'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('没有规则与尚无首次记录均保留管理入口', (tester) async {
    await mount(tester);
    expect(find.text('还没有开启提醒'), findsOneWidget);
    expect(find.text('管理提醒'), findsOneWidget);
  });

  testWidgets('已启用但尚无记录时说明到期日来源', (tester) async {
    await mount(tester, entries: [entry(RecordType.bath)]);
    expect(find.text('记录第一次后，将开始计算到期时间'), findsOneWidget);
    expect(find.text('管理提醒'), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('加载与失败均保留管理入口，重试后显示真实数据', (tester) async {
    final pending = StreamController<List<ReminderScheduleEntry>>();
    addTearDown(pending.close);
    var reads = 0;
    await mount(
      tester,
      stream: (_) => ++reads == 1
          ? pending.stream
          : Stream.value([entry(RecordType.bath, latest: now)]),
    );
    expect(find.text('正在读取提醒'), findsOneWidget);
    expect(find.text('管理提醒'), findsOneWidget);
    pending.addError(StateError('read failed'));
    await flush(tester);
    expect(find.text('提醒暂时读取失败'), findsOneWidget);
    expect(find.text('管理提醒'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await flush(tester);
    expect(find.text('下一项：洗澡，还有 10 天到期'), findsOneWidget);
    expect(reads, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320宽和两倍字体下待办可增高且管理入口可操作', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await mount(
      tester,
      entries: [
        entry(RecordType.dewormInternal, latest: DateTime(2026, 11, 1)),
        entry(RecordType.nailTrim, latest: DateTime(2026, 11, 20)),
        entry(RecordType.earCleaning, latest: DateTime(2026, 11, 22)),
      ],
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('管理提醒'));
    await tester.tap(find.text('管理提醒'));
    await flush(tester);
    expect(find.text('提醒管理页面'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

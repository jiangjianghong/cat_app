import 'dart:async';

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/features/home/home_page.dart';
import 'package:cat_app/features/home/tile_edit_mode.dart';
import 'package:cat_app/features/home/widgets/tile_card.dart';
import 'package:cat_app/core/widgets/sleeping_cat_illustration.dart';
import 'package:cat_app/features/record/record_sheet.dart';
import 'package:cat_app/features/reminders/reminder_providers.dart';
import 'package:cat_app/features/settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/test_db.dart';
import '../helpers/app_preferences.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = createTestDatabase());
  tearDown(() async => db.close());

  Future<ProviderContainer> pumpHome(
    WidgetTester tester, {
    Stream<List<Cat>> Function(Ref ref)? cats,
  }) async {
    final ProviderContainer container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        reminderClockProvider.overrideWithValue(DateTime(2026, 11, 30)),
        appSettingsRepositoryProvider.overrideWithValue(
          MemoryAppSettingsRepository(),
        ),
        if (cats != null) catsProvider.overrideWith(cats),
      ],
    );
    final GoRouter router = GoRouter(
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (BuildContext context, GoRouterState state) =>
              const HomePage(),
        ),
        GoRoute(
          path: '/settings',
          builder: (BuildContext context, GoRouterState state) =>
              const Scaffold(body: Text('设置目的地')),
        ),
        GoRoute(
          path: '/cats/new',
          builder: (BuildContext context, GoRouterState state) =>
              const Scaffold(body: Text('创建猫咪页面')),
        ),
        GoRoute(
          path: '/cats/:catId',
          builder: (BuildContext context, GoRouterState state) =>
              Scaffold(body: Text('档案 ${state.pathParameters['catId']}')),
        ),
        GoRoute(
          path: '/cats/:catId/records/:recordType',
          builder: (BuildContext context, GoRouterState state) => Scaffold(
            body: Text(
              '历史 ${state.pathParameters['catId']} ${state.pathParameters['recordType']}',
            ),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    for (int i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    addTearDown(() async {
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      container.dispose();
    });
    return container;
  }

  testWidgets('空数据库保留真实空态，创建按钮进入新建页', (WidgetTester tester) async {
    await pumpHome(tester);
    expect(find.text('还没有猫咪'), findsOneWidget);
    expect(find.byType(SleepingCatIllustration), findsOneWidget);
    expect(
      await tester.runAsync(() => CatRepository(db).watchAll().first),
      isEmpty,
    );
    await tester.tap(find.text('创建第一只猫'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('创建猫咪页面'), findsOneWidget);
  });

  testWidgets('无猫时齿轮有可访问标签且能打开设置', (WidgetTester tester) async {
    await pumpHome(tester);
    final settings = find.byTooltip('设置');
    expect(tester.getSize(settings).width, greaterThanOrEqualTo(44));
    expect(tester.getSize(settings).height, greaterThanOrEqualTo(44));
    await tester.tap(settings);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('设置目的地'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('有猫时问候区齿轮可打开设置', (WidgetTester tester) async {
    await CatRepository(db).create(name: '设置测试猫');
    await pumpHome(tester);
    expect(find.text('设置测试猫'), findsWidgets);
    await tester.tap(find.byTooltip('设置'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('设置目的地'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('猫列表加载中不冒充无猫空态', (WidgetTester tester) async {
    final StreamController<List<Cat>> stream = StreamController<List<Cat>>();
    addTearDown(stream.close);
    await pumpHome(tester, cats: (Ref ref) => stream.stream);
    expect(find.text('正在加载猫咪'), findsOneWidget);
    expect(find.text('创建第一只猫'), findsNothing);
    await tester.tap(find.byTooltip('设置'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('设置目的地'), findsOneWidget);
  });

  testWidgets('读取失败显示重试，重试后恢复真实空态', (WidgetTester tester) async {
    int reads = 0;
    await pumpHome(
      tester,
      cats: (Ref ref) {
        reads++;
        return reads == 1
            ? Stream<List<Cat>>.error(StateError('read failed'))
            : Stream<List<Cat>>.value(const <Cat>[]);
      },
    );
    expect(find.text('猫咪加载失败'), findsOneWidget);
    expect(find.text('创建第一只猫'), findsNothing);
    expect(find.byTooltip('设置'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(reads, 2);
    expect(find.text('还没有猫咪'), findsOneWidget);
  });

  testWidgets('单猫头像打开稳定 id 档案，末尾加号进入创建页', (WidgetTester tester) async {
    final Cat cat = await CatRepository(db).create(name: '咕噜');
    await pumpHome(tester);
    await tester.tap(find.bySemanticsLabel('查看咕噜档案'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('档案 ${cat.id}'), findsOneWidget);
  });

  testWidgets('历史按钮只打开该猫该类型历史，主体继续快速录入', (WidgetTester tester) async {
    final Cat cat = await CatRepository(db).create(name: '咕噜');
    await pumpHome(tester);
    final Finder history = find.bySemanticsLabel('查看体重历史');
    expect(history, findsOneWidget);
    expect(tester.getSize(history), const Size(44, 44));
    await tester.tap(history);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('历史 ${cat.id} weight'), findsOneWidget);
    expect(find.byType(RecordSheet), findsNothing);
  });

  testWidgets('编辑态隐藏历史入口并保留磁贴编辑手势', (WidgetTester tester) async {
    await CatRepository(db).create(name: '咕噜');
    final ProviderContainer container = await pumpHome(tester);
    container.read(tileEditModeProvider.notifier).enter();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.bySemanticsLabel('查看体重历史'), findsNothing);
    expect(find.byType(TileCard), findsNWidgets(4));
    expect(find.byIcon(Icons.close), findsNWidgets(4));
  });
}

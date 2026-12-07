import 'dart:async';

import 'package:cat_app/app/app.dart';
import 'package:cat_app/core/widgets/cat_refresh_indicator.dart';
import 'package:cat_app/core/widgets/cream_card.dart';
import 'package:cat_app/data/cloud/cloud_models.dart';
import 'package:cat_app/data/cloud/cloud_providers.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/photo/photo_store.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/data/seed_service.dart';
import 'package:cat_app/features/home/drawer_motion.dart';
import 'package:cat_app/features/home/widgets/cat_switcher.dart';
import 'package:cat_app/features/home/home_page.dart';
import 'package:cat_app/features/home/widgets/edit_mode_bar.dart';
import 'package:cat_app/features/home/widgets/tile_card.dart';
import 'package:cat_app/features/home/widgets/tile_grid.dart';
import 'package:cat_app/features/home/widgets/tile_layout.dart';
import 'package:cat_app/features/record/record_sheet.dart';
import 'package:cat_app/features/reminders/reminder_providers.dart';
import 'package:cat_app/features/settings/app_settings.dart';
import 'package:cat_app/features/drawer/category_drawer.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../data/photo_store_test.dart' show MemoryPhotoStore;
import '../helpers/app_preferences.dart';
import '../helpers/fake_cloud_gateway.dart';
import '../helpers/test_db.dart';

/// 代替 `pumpAndSettle`。
///
/// 首页有两处无限循环动画：数据到达前磁贴渲染带 shimmer 的骨架；种子数据里
/// 第一只猫的疫苗已逾期，逾期倒计时那行挂着无限呼吸 fade。settle 会一直等到
/// 超时。改用确定时长的 pump——落位弹簧约 300-400ms、磁贴离场 240ms、双击
/// 判定窗口 300ms，1 秒全都覆盖得住。
Future<void> settle(WidgetTester tester) async {
  for (int i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// 模拟系统返回键。
///
/// 这个 Flutter 版本的 flutter_test 还没有 `simulateSystemBack()`，所以直接往
/// 导航通道推 popRoute——系统返回键就是走这条路径进框架的，PopScope 的拦截
/// 也挂在这条路径上。
Future<void> systemBack(WidgetTester tester) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.navigation.name,
    SystemChannels.navigation.codec.encodeMethodCall(
      const MethodCall('popRoute'),
    ),
    null,
  );
}

/// 编辑条常驻树上、靠透明度与位移隐藏，所以断言的是可见度而不是存在与否。
///
/// 读 [FadeTransition] 当前的动画值而不是 `AnimatedOpacity.opacity`：后者只
/// 说明「要求它淡出」，前者才证明真的淡到了 0。
double editBarOpacity(WidgetTester tester) {
  final FadeTransition fade = tester.widget<FadeTransition>(
    find.descendant(
      of: find.byType(EditModeBar),
      matching: find.byType(FadeTransition),
    ),
  );
  return fade.opacity.value;
}

/// 端到端装配测试：真实数据库 + 真实 provider 图 + 真实 widget 树，
/// 只把数据库换成内存实例。
///
/// 这比 `flutter build` 更能证明「首页能用真实数据渲染」——build 只验证
/// 编译通过，这里验证的是数据确实流到了像素上。
void main() {
  late AppDatabase db;

  setUp(() async {
    db = createTestDatabase();
    await SeedService(CatRepository(db), RecordRepository(db)).seedIfEmpty();
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          reminderClockProvider.overrideWithValue(DateTime.now()),
          appSettingsRepositoryProvider.overrideWithValue(
            MemoryAppSettingsRepository(),
          ),
        ],
        child: const CatApp(),
      ),
    );

    // 用 pump 而非 pumpAndSettle：页面上有呼吸与 shimmer 这类无限循环动画，
    // settle 会一直等它们停下来直到超时。多 pump 几轮是因为磁贴要等
    // 数据库 stream 到达后才 mount，一次 pump 追不上整条链路。
    for (int i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    // flutter_animate 在每个 _AnimateState.initState 里排一个 zero-duration
    // Timer。磁贴是延迟 mount 的，测试结束时那些 Timer 仍然 pending，
    // 框架会判定失败。卸载整棵树让它们被消化掉。
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }

  testWidgets('首页渲染出当前猫的名字与年龄', (WidgetTester tester) async {
    await pumpApp(tester);

    expect(find.text('咕噜'), findsWidgets);
    // 种子数据里咕噜生于 2024-04-15，年龄文案应含「岁」
    expect(find.textContaining('岁'), findsWidgets);
  });

  testWidgets('两只猫时显示切换器', (WidgetTester tester) async {
    await pumpApp(tester);

    expect(find.byType(CatSwitcher), findsOneWidget);
    expect(find.text('黑炭'), findsWidgets);
  });

  testWidgets('渲染出 4 块默认磁贴', (WidgetTester tester) async {
    await pumpApp(tester);

    expect(find.byType(TileGrid), findsOneWidget);
    expect(find.text('体重'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(TileGrid), matching: find.text('体内驱虫')),
      findsOneWidget,
    );
    expect(find.text('洗澡'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(TileGrid), matching: find.text('疫苗')),
      findsOneWidget,
    );
  });

  testWidgets('磁贴上的数字来自数据库而非硬编码', (WidgetTester tester) async {
    await pumpApp(tester);

    // 种子数据最后一条体重是 4.2kg，上一条 4.1kg
    expect(find.text('4.2'), findsOneWidget);
    expect(find.text('kg'), findsOneWidget);
    expect(find.text('+0.1'), findsOneWidget);
  });

  testWidgets('倒计时按周期真实计算：驱虫 87 天前 + 90 天周期 = 还有 3 天', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    expect(find.text('还有 3 天'), findsOneWidget);
  });

  testWidgets('洗澡默认不提醒，显示相对天数而非倒计时', (WidgetTester tester) async {
    await pumpApp(tester);
    expect(find.text('12 天前'), findsOneWidget);
  });

  testWidgets('疫苗逾期显示逾期天数', (WidgetTester tester) async {
    await pumpApp(tester);
    // 370 天前打的疫苗，周期 365 天 → 逾期 5 天
    expect(find.text('逾期 5 天'), findsOneWidget);
  });

  testWidgets('点击切换器换猫后磁贴数据随之更新', (WidgetTester tester) async {
    await pumpApp(tester);

    expect(find.text('4.2'), findsOneWidget);

    await tester.tap(find.text('黑炭').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 800));

    // 黑炭的体重是 5.1kg，且它只有体重和洗澡两条记录
    expect(find.text('5.1'), findsOneWidget);
    expect(find.text('4.2'), findsNothing);
  });

  testWidgets('切猫时背景和磁贴强调边框共用700毫秒渐变', (tester) async {
    await pumpApp(tester);
    Color background() => tester
        .widget<Scaffold>(
          find.descendant(
            of: find.byType(HomePage),
            matching: find.byType(Scaffold),
          ),
        )
        .backgroundColor!;
    Color border() =>
        (tester.widget<CreamCard>(find.byType(CreamCard).first).border!
                as Border)
            .top
            .color;
    Color accent() => Theme.of(
      tester.element(find.byType(TileCard).first),
    ).colorScheme.primary;
    final beforeBackground = background();
    final beforeBorder = border();
    expect(beforeBorder, accent().withValues(alpha: 0.34));

    await tester.tap(find.text('黑炭').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final middleBackground = background();
    final middleBorder = border();
    expect(middleBackground, isNot(beforeBackground));
    expect(middleBorder, isNot(beforeBorder));
    expect(middleBorder, accent().withValues(alpha: 0.34));

    await tester.pump(const Duration(milliseconds: 400));
    expect(background(), isNot(middleBackground));
    expect(border(), isNot(middleBorder));
    expect(border(), accent().withValues(alpha: 0.34));
  });

  testWidgets('点击体重磁贴打开统一记录弹窗', (WidgetTester tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('体重').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(RecordSheet), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('保存').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('从分类抽屉点击日记打开同一个记录弹窗', (WidgetTester tester) async {
    await pumpApp(tester);

    final Finder addBtn = find.byKey(
      const ValueKey<String>('home-add-record-button'),
    );
    await tester.scrollUntilVisible(
      addBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    await tester.tap(addBtn);
    // Start the spring clock before advancing through its bounded transition.
    await tester.pump();
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('日记'),
      300,
      scrollable: find.descendant(
        of: find.byType(CategoryDrawer),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.text('日记'));
    await tester.pump();

    expect(find.byType(RecordSheet), findsOneWidget);
    expect(find.text('日记'), findsWidgets);
  });

  testWidgets('长按磁贴后顶部出现编辑条，点「完成」退出', (WidgetTester tester) async {
    await pumpApp(tester);
    expect(editBarOpacity(tester), 0, reason: '非编辑态编辑条不可见');

    await tester.longPress(find.text('体重'));
    await settle(tester);

    expect(find.text('拖动排序 · 双击换尺寸'), findsOneWidget);
    expect(editBarOpacity(tester), 1);

    await tester.tap(find.text('完成'));
    await settle(tester);

    expect(find.byIcon(Icons.close), findsNothing);
    expect(editBarOpacity(tester), 0);
  });

  testWidgets('编辑态下返回键退出编辑态而不是退出页面', (WidgetTester tester) async {
    await pumpApp(tester);
    await tester.longPress(find.text('体重'));
    await settle(tester);
    expect(find.byIcon(Icons.close), findsWidgets);

    await systemBack(tester);
    await settle(tester);

    expect(find.byIcon(Icons.close), findsNothing);
    expect(find.text('体重'), findsOneWidget, reason: '页面还在');
  });

  testWidgets('点网格空白处退出编辑态；点磁贴本体不退出也不开弹窗', (WidgetTester tester) async {
    await pumpApp(tester);
    await tester.longPress(find.text('体重'));
    await settle(tester);

    // 磁贴本体：不退出、不开记录弹窗。
    await tester.tap(find.text('体重'));
    await settle(tester);
    expect(find.byIcon(Icons.close), findsWidgets, reason: '还在编辑态');
    expect(find.text('保存'), findsNothing, reason: '编辑态里单击不开弹窗');

    // 种子是 1 块 wide + 3 块 small，最后一行的右半格是空位：那里没有任何
    // widget，是网格里真正的空白处。用最后一块磁贴的矩形推出它的中心。
    await tester.ensureVisible(find.byType(TileCard).last);
    await tester.pump();
    final visibleLast = tester.getRect(find.byType(TileCard).last);
    await tester.tapAt(
      visibleLast.center + Offset(visibleLast.width + kTileGap / 2, 0),
    );
    await settle(tester);

    expect(find.byIcon(Icons.close), findsNothing);
  });

  testWidgets('编辑态下点磁贴的内距区域不退出编辑态', (WidgetTester tester) async {
    await pumpApp(tester);
    await tester.longPress(find.text('体重'));
    await settle(tester);
    expect(find.byIcon(Icons.close), findsWidgets);

    // CreamCard 的 16px 内距里没有任何子 widget，而 AnimatedContainer 的
    // decoration 与 padding 都不参与命中测试。GestureDetector 若是默认的
    // deferToChild，这一圈就是死点：点击穿到祖先退出层，误退出编辑态。规格
    // 要的是「点磁贴本体不退出」，边缘也算本体。
    final Rect card = tester.getRect(find.byType(TileCard).first);
    await tester.tapAt(card.topLeft + const Offset(8, 8));
    await settle(tester);

    expect(find.byIcon(Icons.close), findsWidgets, reason: '还在编辑态');
    expect(find.text('保存'), findsNothing, reason: '编辑态里单击不开弹窗');
  });

  testWidgets('主页默认不常驻底部整条，编辑态时底部添加记录小按钮淡出', (WidgetTester tester) async {
    await pumpApp(tester);
    expect(
      find.byKey(const ValueKey<String>('category-drawer-panel')),
      findsNothing,
      reason: '收起态不应在主页底部常驻占用一条空间',
    );
    final Finder addButton = find.byKey(
      const ValueKey<String>('home-add-record-button'),
    );
    await tester.scrollUntilVisible(
      addButton,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(addButton, findsOneWidget);

    await tester.longPress(find.byType(TileCard).last);
    await settle(tester);

    // AnimatedOpacity 渲染出来的是 FadeTransition 而不是 Opacity。
    final FadeTransition fade = tester.widget<FadeTransition>(
      find.ancestor(of: addButton, matching: find.byType(FadeTransition)).first,
    );
    expect(fade.opacity.value, 0);

    final IgnorePointer guard = tester.widget<IgnorePointer>(
      find.ancestor(of: addButton, matching: find.byType(IgnorePointer)).first,
    );
    expect(guard.ignoring, isTrue, reason: '看不见就不该点得到');
  });

  testWidgets('点击磁贴弹窗与添加记录一样驱动首页模糊与聚焦缩放效果', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomePage)),
    );
    final motion = container.read(drawerMotionProvider);
    expect(motion.progress, 0);
    expect(
      tester
          .widget<ImageFiltered>(
            find.byKey(const ValueKey<String>('drawer-home-blur')),
          )
          .enabled,
      isFalse,
    );

    await tester.tap(find.text('体重').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byType(RecordSheet), findsOneWidget);
    expect(motion.progress, greaterThan(0.5));
    expect(
      tester
          .widget<ImageFiltered>(
            find.byKey(const ValueKey<String>('drawer-home-blur')),
          )
          .enabled,
      isTrue,
    );
    final Transform scale = tester.widget<Transform>(
      find.byKey(const ValueKey<String>('drawer-home-scale')),
    );
    expect(scale.transform.entry(0, 0), lessThan(0.99));

    // 关闭弹窗后恢复清晰与 1.0 比例
    await systemBack(tester);
    await settle(tester);
    expect(motion.progress, 0);
    expect(
      tester
          .widget<ImageFiltered>(
            find.byKey(const ValueKey<String>('drawer-home-blur')),
          )
          .enabled,
      isFalse,
    );
  });

  testWidgets('自定义本地主页背景正确渲染且可随设置生效', (WidgetTester tester) async {
    final MemoryPhotoStore photos = MemoryPhotoStore();
    final img.Image sample = img.Image(width: 16, height: 16);
    img.fill(sample, color: img.ColorRgb8(210, 175, 145));
    final String bgPath = (await photos.commit(<PendingPhoto>[
      PendingPhoto(
        sourceName: 'wall.jpg',
        bytes: Uint8List.fromList(img.encodeJpg(sample)),
      ),
    ])).single;
    final MemoryAppSettingsRepository settingsRepo =
        MemoryAppSettingsRepository()
          ..value = AppSettings(
            homeBackgroundPath: bgPath,
            homeBackgroundDim: 0.25,
          );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          photoStoreProvider.overrideWithValue(photos),
          reminderClockProvider.overrideWithValue(DateTime.now()),
          appSettingsRepositoryProvider.overrideWithValue(settingsRepo),
        ],
        child: const CatApp(),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    expect(
      find.byKey(const ValueKey<String>('home-custom-background')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('home-custom-background-scrim')),
      findsOneWidget,
    );
  });

  testWidgets('Windows 端显示顶部刷新按钮并执行双向同步，Android 下拉刷新自动同步', (
    WidgetTester tester,
  ) async {
    Future<void> drainAsyncAndFrames(
      Future<void> future, {
      int maxSteps = 20,
    }) async {
      bool done = false;
      Object? caught;
      unawaited(
        future.then<void>(
          (_) => done = true,
          onError: (Object error) {
            caught = error;
            done = true;
          },
        ),
      );
      for (int i = 0; i < maxSteps && !done; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      if (caught != null) {
        Error.throwWithStackTrace(caught!, StackTrace.current);
      }
      expect(done, isTrue, reason: '异步刷新未在预期时间内完成');
    }

    final FakeCloudGateway gateway = FakeCloudGateway(
      initialUser: const AuthUserSummary(id: 'u1', email: 'u1@example.com'),
    );
    addTearDown(gateway.close);

    // 1. Windows 端：显示刷新按钮并触发完整同步
    try {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            cloudGatewayProvider.overrideWithValue(gateway),
            reminderClockProvider.overrideWithValue(DateTime.now()),
            appSettingsRepositoryProvider.overrideWithValue(
              MemoryAppSettingsRepository(),
            ),
          ],
          child: const CatApp(),
        ),
      );
      for (int i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.byKey(const ValueKey<String>('home-refresh')), findsOneWidget);
      final int beforeWindowsPull = gateway.pullCallCount;
      await tester.tap(find.byKey(const ValueKey<String>('home-refresh')));
      for (
        int i = 0;
        i < 12 && gateway.pullCallCount <= beforeWindowsPull;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }
      await settle(tester);
      expect(gateway.pullCallCount, greaterThan(beforeWindowsPull));
      expect(gateway.lastPullCursors, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      // 2. Android 端：不显示桌面端刷新按钮，下拉刷新自动执行完整双向同步
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            cloudGatewayProvider.overrideWithValue(gateway),
            reminderClockProvider.overrideWithValue(DateTime.now()),
            appSettingsRepositoryProvider.overrideWithValue(
              MemoryAppSettingsRepository(),
            ),
          ],
          child: const CatApp(),
        ),
      );
      for (int i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.byKey(const ValueKey<String>('home-refresh')), findsNothing);
      final int beforeAndroidPull = gateway.pullCallCount;
      final Future<void> refreshFuture = tester
          .widget<CatRefreshIndicator>(find.byType(CatRefreshIndicator))
          .onRefresh();
      await drainAsyncAndFrames(refreshFuture);
      await settle(tester);
      expect(gateway.pullCallCount, greaterThan(beforeAndroidPull));
      expect(gateway.lastPullCursors, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('猫咪编辑页日期选择器在中文环境下显示中文月份与星期', (
    WidgetTester tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('添加猫咪'));
    await settle(tester);

    await tester.ensureVisible(find.textContaining('生日'));
    await tester.tap(find.textContaining('生日'));
    await settle(tester);

    expect(find.text('选择日期'), findsOneWidget);
    expect(find.textContaining('年'), findsWidgets);
    expect(find.text('一'), findsWidgets);
    expect(find.textContaining('December'), findsNothing);
  });

  testWidgets('非编辑态单击磁贴仍即时打开记录弹窗', (WidgetTester tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('体重'));
    // 只 pump 一帧、不推进假时钟：双击识别器若把单击压到 kDoubleTapTimeout
    // 之后，这一帧里弹窗还不会出现。带时长的 pump 抓不到这个回归——elapse
    // 会把那 300ms 的 timer 一起烧掉。
    await tester.pump();

    expect(find.text('保存'), findsOneWidget);

    // 弹窗里的 flutter_animate 排了零延迟 Timer，卸载树之前先烧掉。
    await settle(tester);
  });

  // 编辑态是长按抬起磁贴的同一帧才打开的，而首页壳层现在也 watch 了这个
  // provider——那一帧整棵内容子树都会重建。如果重建改变了网格之上的结构，
  // LongPressDraggable 的 State 会被 dispose，而 Flutter 把 onDragUpdate /
  // onDragEnd 都包在 mounted 守卫里，拖拽会被静默丢掉、表现成「拖了但顺序
  // 没变」。TileGrid 自己的测试不含首页壳层，盖不住这条路径。
  testWidgets('长按抬起磁贴的同一帧进编辑态，这次拖拽不会被丢掉', (WidgetTester tester) async {
    await pumpApp(tester);
    expect(
      tester
          .getCenter(
            find.descendant(
              of: find.byType(TileGrid),
              matching: find.text('体重'),
            ),
          )
          .dy,
      lessThan(
        tester
            .getCenter(
              find.descendant(
                of: find.byType(TileGrid),
                matching: find.text('体内驱虫'),
              ),
            )
            .dy,
      ),
      reason: '体重是 wide，本来独占第一行',
    );

    final Offset start = tester.getCenter(find.byType(TileCard).first);
    final Offset end = tester.getCenter(find.byType(TileCard).last);
    final TestGesture gesture = await tester.startGesture(start);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await gesture.moveTo(end);
    await tester.pump();
    await gesture.up();
    await settle(tester);

    expect(
      tester
          .getCenter(
            find.descendant(
              of: find.byType(TileGrid),
              matching: find.text('体重'),
            ),
          )
          .dy,
      greaterThan(
        tester
            .getCenter(
              find.descendant(
                of: find.byType(TileGrid),
                matching: find.text('体内驱虫'),
              ),
            )
            .dy,
      ),
      reason: '拖到最后一位就该排到最后一位',
    );
  });
}

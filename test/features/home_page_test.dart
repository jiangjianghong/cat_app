import 'package:cat_app/app/app.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/data/seed_service.dart';
import 'package:cat_app/features/home/widgets/cat_switcher.dart';
import 'package:cat_app/features/home/widgets/tile_grid.dart';
import 'package:cat_app/features/record/record_sheet.dart';
import 'package:cat_app/features/drawer/category_drawer.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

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
        overrides: [databaseProvider.overrideWithValue(db)],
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
    expect(find.text('体内驱虫'), findsOneWidget);
    expect(find.text('洗澡'), findsOneWidget);
    expect(find.text('疫苗'), findsOneWidget);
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

    await tester.tap(find.text('添加记录').first);
    await tester.pump(const Duration(milliseconds: 300));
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
}

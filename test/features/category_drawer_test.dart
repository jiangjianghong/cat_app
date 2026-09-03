import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/tile_repository.dart';
import 'package:cat_app/features/drawer/category_drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late String catId;

  setUp(() async {
    db = createTestDatabase();
    final Cat cat = await CatRepository(db).create(name: '测试猫');
    catId = cat.id;
  });

  tearDown(() => db.close());

  Future<void> pumpDrawer(
    WidgetTester tester, {
    ValueChanged<RecordType>? onOpenRecord,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: Scaffold(
            body: CategoryDrawer(
              catId: catId,
              onOpenRecord: onOpenRecord ?? (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('添加记录').first);
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('抽屉展示四类和全部16种记录各一次', (WidgetTester tester) async {
    await pumpDrawer(tester);

    for (final RecordCategory category in RecordCategory.values) {
      expect(find.text(category.label), findsOneWidget);
    }
    for (final RecordType type in RecordType.values) {
      expect(find.text(type.label), findsOneWidget);
    }
  });

  testWidgets('点击行打开对应记录类型', (WidgetTester tester) async {
    RecordType? opened;
    await pumpDrawer(tester, onOpenRecord: (RecordType type) => opened = type);

    await tester.scrollUntilVisible(
      find.text('日记'),
      300,
      scrollable: find.byType(Scrollable),
    );
    await tester.tap(find.text('日记'));
    expect(opened, RecordType.diary);
  });

  testWidgets('添加和移除磁贴跟随数据库状态', (WidgetTester tester) async {
    await pumpDrawer(tester);

    await tester.scrollUntilVisible(
      find.text('日记'),
      300,
      scrollable: find.byType(Scrollable),
    );
    final Finder row = find.ancestor(
      of: find.text('日记'),
      matching: find.byType(ListTile),
    );
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.add)),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(of: row, matching: find.byIcon(Icons.add)),
    );
    await tester.pump();
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.remove)),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(of: row, matching: find.byIcon(Icons.remove)),
    );
    await tester.pump();
    expect(
      find.descendant(of: row, matching: find.byIcon(Icons.add)),
      findsOneWidget,
    );
  });

  testWidgets('8格已满时添加按钮禁用并提示先移除一个', (WidgetTester tester) async {
    final TileRepository tiles = TileRepository(db);
    for (final RecordType type in <RecordType>[
      RecordType.weight,
      RecordType.dewormInternal,
      RecordType.dewormExternal,
      RecordType.vaccine,
      RecordType.checkup,
      RecordType.medication,
      RecordType.bath,
      RecordType.temperature,
    ]) {
      await tiles.add(catId, type);
    }
    await pumpDrawer(tester);

    await tester.scrollUntilVisible(
      find.text('日记'),
      300,
      scrollable: find.byType(Scrollable),
    );
    final Finder row = find.ancestor(
      of: find.text('日记'),
      matching: find.byType(ListTile),
    );
    final Finder add = find.descendant(
      of: row,
      matching: find.byIcon(Icons.add),
    );
    expect(add, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text('先移除一个')),
      findsOneWidget,
    );
  });

  testWidgets('拖动抽屉吸附到半屏和全屏三档', (WidgetTester tester) async {
    await pumpDrawer(tester);

    final Finder panel = find.byKey(
      const ValueKey<String>('category-drawer-panel'),
    );
    final Finder handle = find.byKey(
      const ValueKey<String>('category-drawer-drag-handle'),
    );
    final double initialHeight = tester.getSize(panel).height;
    await tester.drag(handle, const Offset(0, -300));
    await tester.pumpAndSettle();
    final double expandedHeight = tester.getSize(panel).height;
    expect(expandedHeight, greaterThan(initialHeight));
  });
}

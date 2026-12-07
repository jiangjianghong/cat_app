import 'dart:typed_data';

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/features/cat/widgets/stored_photo.dart';
import 'package:cat_app/features/home/widgets/cat_switcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Cat cat(String id, String name, {String? avatarPath}) => Cat(
  id: id,
  name: name,
  avatarPath: avatarPath,
  gender: Gender.unknown,
  isNeutered: false,
  themeColorIndex: 0,
  sortOrder: 0,
  createdAt: 0,
  updatedAt: 0,
);

void main() {
  Future<ProviderContainer> pumpSwitcher(
    WidgetTester tester,
    List<Cat> cats, {
    ValueChanged<Cat>? onOpenProfile,
    VoidCallback? onAddCat,
    Future<Uint8List?> Function(String path)? readPhoto,
    double textScale = 1,
    bool reduceMotion = false,
  }) async {
    final ProviderContainer container = ProviderContainer(
      overrides: [
        catsProvider.overrideWith((Ref ref) => Stream<List<Cat>>.value(cats)),
        if (readPhoto != null)
          storedPhotoBytesProvider.overrideWith(
            (Ref ref, String path) => readPhoto(path),
          ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                textScaler: TextScaler.linear(textScale),
                disableAnimations: reduceMotion,
              ),
              child: CatSwitcher(
                onOpenProfile: onOpenProfile,
                onAddCat: onAddCat,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    addTearDown(() async {
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });
    return container;
  }

  testWidgets('单猫仍显示头像，点当前猫打开档案，加号新建', (WidgetTester tester) async {
    Cat? opened;
    int additions = 0;
    await pumpSwitcher(
      tester,
      <Cat>[cat('only', '咕噜')],
      onOpenProfile: (Cat value) => opened = value,
      onAddCat: () => additions++,
    );
    final Finder profile = find.bySemanticsLabel('查看咕噜档案');
    final Finder add = find.bySemanticsLabel('添加猫咪');
    expect(profile, findsOneWidget);
    expect(add, findsOneWidget);
    expect(tester.getSize(profile).width, greaterThanOrEqualTo(44));
    expect(tester.getSize(profile).height, greaterThanOrEqualTo(44));
    await tester.tap(profile);
    await tester.tap(add);
    expect(opened?.id, 'only');
    expect(additions, 1);
  });

  testWidgets('点非当前猫先切换，再次点击才进入该猫档案', (WidgetTester tester) async {
    final List<Cat> opened = <Cat>[];
    final ProviderContainer container = await pumpSwitcher(tester, <Cat>[
      cat('one', '咕噜'),
      cat('two', '黑炭'),
    ], onOpenProfile: opened.add);
    await tester.tap(find.bySemanticsLabel('切换到黑炭'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(container.read(selectedCatIdProvider), 'two');
    expect(opened, isEmpty);
    await tester.tap(find.bySemanticsLabel('查看黑炭档案'));
    expect(opened.single.id, 'two');
  });

  testWidgets('真实头像路径使用 StoredPhoto，读取失败回退名字首字', (WidgetTester tester) async {
    await pumpSwitcher(tester, <Cat>[
      cat('only', '咕噜', avatarPath: 'photos/avatar.jpg'),
    ], readPhoto: (String path) async => null);
    expect(find.byType(StoredPhoto), findsOneWidget);
    expect(
      tester.widget<StoredPhoto>(find.byType(StoredPhoto)).path,
      'photos/avatar.jpg',
    );
    expect(find.text('咕'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('大字体头像条可以增高', (WidgetTester tester) async {
    await pumpSwitcher(tester, <Cat>[cat('only', '咕噜')], textScale: 2);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(CatSwitcher)).height, greaterThan(72));
  });

  testWidgets('切猫头像在转场中移向中心，完成后恢复且可快速再次切换', (tester) async {
    final container = await pumpSwitcher(tester, [
      cat('one', '咕噜'),
      cat('two', '黑炭'),
    ]);
    final before = tester.getCenter(find.bySemanticsLabel('切换到黑炭'));
    await tester.tap(find.bySemanticsLabel('切换到黑炭'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final during = tester.getCenter(find.bySemanticsLabel('查看黑炭档案'));
    final center = tester.getCenter(find.byType(CatSwitcher));
    expect(
      (during.dx - center.dx).abs(),
      lessThan(2),
      reason:
          'before $before during $during center $center; '
          '${tester.widget<Transform>(find.byKey(const ValueKey('cat-focus-two'))).transform}',
    );
    expect(during.dx, greaterThan(before.dx));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getCenter(find.bySemanticsLabel('查看黑炭档案')).dx, before.dx);
    await tester.tap(find.bySemanticsLabel('切换到咕噜'));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.bySemanticsLabel('切换到黑炭'));
    await tester.pump(const Duration(milliseconds: 750));
    expect(container.read(selectedCatIdProvider), 'two');
    expect(tester.takeException(), isNull);
  });

  testWidgets('减弱动画切猫立即更新且不排入动画帧', (tester) async {
    final container = await pumpSwitcher(tester, [
      cat('one', '咕噜'),
      cat('two', '黑炭'),
    ], reduceMotion: true);
    await tester.tap(find.bySemanticsLabel('切换到黑炭'));
    await tester.pumpAndSettle();
    expect(container.read(selectedCatIdProvider), 'two');
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}

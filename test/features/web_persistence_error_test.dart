import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/db/web_database_options.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/features/cat/cat_profile_page.dart';
import 'package:cat_app/features/home/home_page.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final error = WebPersistenceUnavailable({MissingBrowserFeature.indexedDb});

  Widget host(Widget child) => MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: child!,
    ),
    home: child,
  );

  testWidgets('首页解释无持久化存储并可重试，不显示新建成功路径', (tester) async {
    var fail = true;
    var reads = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          catsProvider.overrideWith((ref) {
            reads++;
            return fail
                ? Stream<List<Cat>>.error(error)
                : Stream<List<Cat>>.value(const <Cat>[]);
          }),
        ],
        child: host(const HomePage()),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text(error.message), findsOneWidget);
    expect(find.text('创建第一只猫'), findsNothing);
    expect(find.text('猫咪加载失败'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(reads, 1, reason: '永久存储能力错误应直接显示，不自动重试同一失败连接');
    expect(find.text(error.message), findsOneWidget);
    fail = false;
    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump();

    expect(reads, 2);
    expect(find.text(error.message), findsNothing);
    expect(find.text('创建第一只猫'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('深链档案页显示同一存储原因和重试', (tester) async {
    var reads = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          catProvider('saved-cat').overrideWith((ref) {
            reads++;
            return Stream<Cat?>.error(error);
          }),
        ],
        child: host(const CatProfilePage(catId: 'saved-cat')),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text(error.message), findsOneWidget);
    expect(find.text('找不到这只猫咪'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(reads, 1, reason: '永久存储能力错误应等待用户重试');
    expect(find.text(error.message), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump();
    expect(reads, 2);
    expect(find.text(error.message), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

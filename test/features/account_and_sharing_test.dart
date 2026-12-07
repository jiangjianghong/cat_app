import 'package:cat_app/data/cloud/cloud_models.dart';
import 'package:cat_app/data/cloud/cloud_providers.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/record_presentation.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/features/account/auth_page.dart';
import 'package:cat_app/features/account/cat_sharing_page.dart';
import 'package:cat_app/features/detail/record_detail_sheet.dart';
import 'package:cat_app/features/settings/settings_page.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_cloud_gateway.dart';
import '../helpers/test_db.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('SettingsPage 未登录展示登录入口，登录后展示昵称与同步状态', (
    WidgetTester tester,
  ) async {
    final AppDatabase db = createTestDatabase();
    final FakeCloudGateway gateway = FakeCloudGateway();
    addTearDown(() async {
      await gateway.close();
      await db.close();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          cloudGatewayProvider.overrideWithValue(gateway),
        ],
        child: const MaterialApp(home: SettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('settings-account-guest')), findsOneWidget);
    expect(find.text('登录 / 注册账号'), findsOneWidget);

    // 切换为已登录并写入本地档案缓存
    await db
        .into(db.cachedProfiles)
        .insert(
          CachedProfilesCompanion.insert(
            userId: 'u1',
            username: 'miaomiao',
            displayName: '奶油铲屎官',
            avatarKey: const Value<String>('ginger_cat'),
            updatedAt: 1000,
          ),
        );
    gateway.setUser(const AuthUserSummary(id: 'u1', email: 'miao@example.com'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('settings-account-signed-in')),
      findsOneWidget,
    );
    expect(find.text('奶油铲屎官'), findsOneWidget);
  });

  testWidgets('AuthPage 支持用户名登录及切换到邮箱验证码找回密码流程', (
    WidgetTester tester,
  ) async {
    final AppDatabase db = createTestDatabase();
    final FakeCloudGateway gateway = FakeCloudGateway();
    addTearDown(() async {
      await gateway.close();
      await db.close();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          cloudGatewayProvider.overrideWithValue(gateway),
        ],
        child: const MaterialApp(home: AuthPage()),
      ),
    );
    await tester.pumpAndSettle();

    // 切换至忘记密码 -> 看到第 1 步发验证码表单
    await tester.tap(find.byKey(const ValueKey<String>('auth-forgot-password')));
    await tester.pumpAndSettle();
    expect(find.text('第 1 步：输入注册邮箱获取 6 位验证码'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('auth-reset-email')),
      'owner@example.com',
    );
    await tester.tap(find.byKey(const ValueKey<String>('auth-reset-send')));
    await tester.pumpAndSettle();
    expect(find.text('第 2 步：输入邮件收到的 6 位验证码'), findsOneWidget);
  });

  testWidgets('CatSharingPage 共同管理员可发邀请且看到退出管理，不显示移出成员菜单', (
    WidgetTester tester,
  ) async {
    final AppDatabase db = createTestDatabase();
    final FakeCloudGateway gateway = FakeCloudGateway(
      initialUser: const AuthUserSummary(id: 'admin-1', email: 'admin@example.com'),
    );
    gateway.sharingOverview = CatSharingOverview(
      catId: 'cat-1',
      shareCode: 'CAT-A7K9M2P4',
      ownerId: 'owner-1',
      myRole: CatRole.admin,
      members: <CatMemberInfo>[
        CatMemberInfo(
          userId: 'owner-1',
          role: CatRole.owner,
          username: 'owner_u',
          displayName: '爸爸',
          avatarKey: 'cream_paw',
          joinedAt: DateTime(2026, 12, 1),
        ),
        CatMemberInfo(
          userId: 'admin-1',
          role: CatRole.admin,
          username: 'admin_u',
          displayName: '妈妈',
          avatarKey: 'lotus_pink',
          joinedAt: DateTime(2026, 12, 2),
        ),
      ],
      activeInviteCodes: const <CatInviteCodeInfo>[],
      pendingDirectInvites: const <CatDirectInviteInfo>[],
    );
    addTearDown(() async {
      await gateway.close();
      await db.close();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          cloudGatewayProvider.overrideWithValue(gateway),
        ],
        child: const MaterialApp(home: CatSharingPage(catId: 'cat-1')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('CAT-A7K9M2P4'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('sharing-create-code')), findsOneWidget);

    final Finder listScrollable = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;

    // 共同管理员也能按账号发出邀请
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('sharing-direct-invite-input')),
      200,
      scrollable: listScrollable,
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('sharing-direct-invite-input')),
      'sister_u',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('sharing-direct-invite-submit')),
    );
    await tester.pumpAndSettle();
    expect(gateway.createdDirectInviteCount, 1);
    expect(gateway.lastDirectInviteIdentifier, 'sister_u');

    // 滚动到底部：共同管理员看到退出管理，不显示移出成员菜单
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('sharing-leave-cat')),
      200,
      scrollable: listScrollable,
    );
    expect(find.byKey(const ValueKey<String>('sharing-leave-cat')), findsOneWidget);
    expect(find.byTooltip('管理成员'), findsNothing);
  });

  testWidgets('RecordDetailSheet 展示记录录入人昵称', (WidgetTester tester) async {
    final AppDatabase db = createTestDatabase();
    final FakeCloudGateway gateway = FakeCloudGateway();
    addTearDown(() async {
      await gateway.close();
      await db.close();
    });

    await db
        .into(db.cachedProfiles)
        .insert(
          CachedProfilesCompanion.insert(
            userId: 'creator-1',
            username: 'mama',
            displayName: '妈妈',
            avatarKey: const Value<String>('lotus_pink'),
            updatedAt: 1000,
          ),
        );

    final RecordPresentation presentation = RecordPresentation(
      recordId: 'r1',
      catId: 'c1',
      type: RecordType.weight,
      occurredAt: DateTime(2026, 12, 7, 10, 30),
      primarySummary: '4.5 kg',
      details: const <String, String>{},
      photoPaths: const <String>[],
      createdBy: 'creator-1',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          cloudGatewayProvider.overrideWithValue(gateway),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) => ElevatedButton(
                onPressed: () => showRecordDetailSheet(
                  context,
                  record: presentation,
                  allowActions: false,
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('由 妈妈 记录'), findsOneWidget);
  });
}

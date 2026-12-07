import 'package:cat_app/app/app.dart';
import 'package:cat_app/app/app_router.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/features/home/home_page.dart';
import 'package:cat_app/features/reminders/reminder_providers.dart';
import 'package:cat_app/features/settings/app_settings.dart';
import 'package:cat_app/features/settings/backup_section.dart';
import 'package:cat_app/features/settings/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_preferences.dart';
import '../helpers/test_db.dart';

class _Notifications extends NotificationController {
  @override
  NotificationState build() => const NotificationState();
}

void main() {
  late AppDatabase database;
  late ProviderContainer container;

  Future<void> flush(WidgetTester tester) async {
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> mount(
    WidgetTester tester, {
    AppSettings settings = const AppSettings(),
  }) async {
    database = createTestDatabase();
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        databaseProvider.overrideWithValue(database),
        catsProvider.overrideWith((_) => Stream.value(const <Cat>[])),
        appSettingsRepositoryProvider.overrideWithValue(
          MemoryAppSettingsRepository()..value = settings,
        ),
        notificationControllerProvider.overrideWith(_Notifications.new),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const CatApp()),
    );
    await flush(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      container.dispose();
      await database.close();
    });
  }

  testWidgets('首页设置入口使用真实路由并装配完整备份区域', (tester) async {
    await mount(tester);
    await tester.tap(find.byTooltip('设置'));
    await flush(tester);
    expect(find.byType(SettingsPage), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byType(BackupSection),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byType(BackupSection), findsOneWidget);
    expect(find.byType(RouteProblemPage), findsNothing);
    await tester.tap(find.byTooltip('返回'));
    await flush(tester);
    expect(find.byType(HomePage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('已保存主题与减弱动画在应用根部恢复并响应更改', (tester) async {
    await mount(
      tester,
      settings: const AppSettings(
        themeMode: ThemeMode.dark,
        reduceMotion: true,
      ),
    );
    BuildContext homeContext() => tester.element(find.byType(HomePage));
    expect(Theme.of(homeContext()).brightness, Brightness.dark);
    expect(MediaQuery.disableAnimationsOf(homeContext()), isTrue);
    final controller = container.read(appSettingsProvider.notifier);
    await controller.setThemeMode(ThemeMode.light);
    await controller.setReduceMotion(false);
    await flush(tester);
    expect(Theme.of(homeContext()).brightness, Brightness.light);
    expect(MediaQuery.disableAnimationsOf(homeContext()), isFalse);
    expect(tester.takeException(), isNull);
  });
}

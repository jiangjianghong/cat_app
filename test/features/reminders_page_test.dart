import 'dart:async';

import 'package:cat_app/core/theme/app_theme.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/models/reminder_schedule.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/reminder_repository.dart';
import 'package:cat_app/features/reminders/reminder_providers.dart';
import 'package:cat_app/features/reminders/reminders_page.dart';
import 'package:cat_app/features/settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/app_preferences.dart';

typedef _Write = ({
  String catId,
  RecordType type,
  int interval,
  int advance,
  bool enabled,
});

class _ReminderRepository implements ReminderRepository {
  final writes = <_Write>[];
  int failures = 0;
  Completer<void>? pending;

  @override
  Future<void> upsert({
    required String catId,
    required RecordType type,
    required int intervalDays,
    required bool enabled,
    int advanceDays = 3,
  }) async {
    writes.add((
      catId: catId,
      type: type,
      interval: intervalDays,
      advance: advanceDays,
      enabled: enabled,
    ));
    if (failures > 0) {
      failures--;
      throw StateError('save failed');
    }
    await pending?.future;
  }

  @override
  Future<int> upsertForAllCats({
    required RecordType type,
    required int intervalDays,
    required bool enabled,
    int advanceDays = 3,
  }) async {
    writes.add((
      catId: '*',
      type: type,
      interval: intervalDays,
      advance: advanceDays,
      enabled: enabled,
    ));
    if (failures > 0) {
      failures--;
      throw StateError('save failed');
    }
    await pending?.future;
    return 2;
  }

  @override
  Future<int> applyDefaultIntervalsToAllCats(
    Map<RecordType, int> intervals,
  ) async => 0;

  @override
  Stream<List<ReminderRule>> watchAll() => Stream.value([]);

  @override
  Stream<List<ReminderRule>> watchAllForCat(String catId) => Stream.value([]);

  @override
  Stream<ReminderRule?> watchRule(String catId, RecordType type) =>
      Stream.value(null);

  @override
  Stream<List<ReminderScheduleEntry>> watchSchedule() => Stream.value([]);
}

class _Notifications extends NotificationController {
  _Notifications(this.initial);
  final NotificationState initial;
  int enableCalls = 0;
  int refreshCalls = 0;
  NotificationState? refreshedState;

  @override
  NotificationState build() => initial;

  void update(NotificationState value) => state = value;

  @override
  Future<void> enable() async {
    enableCalls++;
    state = const NotificationState(supported: true, granted: true);
  }

  @override
  Future<void> refresh() async {
    refreshCalls++;
    final refreshed = refreshedState;
    if (refreshed != null) state = refreshed;
  }
}

class _SettingsRepository extends MemoryAppSettingsRepository {
  Completer<AppSettings>? loading;
  int failures = 0;

  @override
  Future<AppSettings> load() async {
    if (failures > 0) {
      failures--;
      throw StateError('settings unavailable');
    }
    return loading == null ? value : await loading!.future;
  }
}

Cat _cat(String id, String name) => Cat(
  id: id,
  name: name,
  gender: Gender.unknown,
  isNeutered: false,
  themeColorIndex: 0,
  sortOrder: 0,
  createdAt: 0,
  updatedAt: 0,
);

ReminderRule _rule({
  String catId = 'a',
  RecordType type = RecordType.dewormInternal,
  int interval = 90,
  int advance = 3,
  bool enabled = true,
}) => ReminderRule(
  id: '$catId-${type.storageKey}',
  catId: catId,
  recordType: type.storageKey,
  intervalDays: interval,
  advanceDays: advance,
  enabled: enabled,
  createdAt: 0,
  updatedAt: 0,
);

void main() {
  final now = DateTime(2026, 11, 30, 12);

  Future<void> flush(WidgetTester tester) async {
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<ProviderContainer> mount(
    WidgetTester tester, {
    List<Cat>? cats,
    String? selectedCatId,
    Map<String, List<ReminderRule>> rules = const {},
    List<ReminderScheduleEntry> schedule = const [],
    _ReminderRepository? repository,
    _Notifications? notifications,
    AppSettingsRepository? settingsRepository,
    Stream<List<Cat>> Function(Ref ref)? catsStream,
    Stream<List<ReminderRule>> Function(Ref ref, String catId)? rulesStream,
    Stream<List<ReminderScheduleEntry>> Function(Ref ref)? scheduleStream,
    double textScale = 1,
  }) async {
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        catsProvider.overrideWith(
          catsStream ?? (_) => Stream.value(cats ?? [_cat('a', '花花')]),
        ),
        reminderRulesProvider.overrideWith(
          rulesStream ?? (_, catId) => Stream.value(rules[catId] ?? []),
        ),
        reminderScheduleProvider.overrideWith(
          scheduleStream ?? (_) => Stream.value(schedule),
        ),
        reminderClockProvider.overrideWithValue(now),
        reminderRepositoryProvider.overrideWithValue(
          repository ?? _ReminderRepository(),
        ),
        notificationControllerProvider.overrideWith(
          () => notifications ?? _Notifications(const NotificationState()),
        ),
        appSettingsRepositoryProvider.overrideWithValue(
          settingsRepository ?? MemoryAppSettingsRepository(),
        ),
      ],
    );
    if (selectedCatId != null) {
      container.read(selectedCatIdProvider.notifier).select(selectedCatId);
    }
    final router = GoRouter(
      initialLocation: '/reminders',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('首页目的地')),
        ),
        GoRoute(path: '/reminders', builder: (_, _) => const RemindersPage()),
        GoRoute(
          path: '/settings',
          builder: (_, _) => const Scaffold(body: Text('设置目的地')),
        ),
        GoRoute(
          path: '/cats/new',
          builder: (_, _) => const Scaffold(body: Text('创建猫咪目的地')),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: buildAppTheme(
            brightness: Brightness.light,
            accent: Colors.orange,
          ),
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
    return container;
  }

  Finder card(String catId, [RecordType type = RecordType.dewormInternal]) =>
      find.byKey(ValueKey('reminder-$catId-${type.storageKey}'));

  Future<void> openEditor(WidgetTester tester, {String catId = 'a'}) async {
    await tester.ensureVisible(card(catId));
    await tester.tap(card(catId));
    await flush(tester);
  }

  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(find.text('保存提醒'));
    await tester.tap(find.text('保存提醒'));
    await flush(tester);
  }

  String input(WidgetTester tester, String key) =>
      tester.widget<TextFormField>(find.byKey(ValueKey(key))).controller!.text;

  testWidgets('无猫时可创建第一只猫，桌面平台明确使用应用内提醒', (tester) async {
    await mount(tester, cats: []);
    expect(find.text('当前平台使用应用内提醒'), findsOneWidget);
    expect(find.text('开启系统通知'), findsNothing);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    await tester.tap(find.text('创建第一只猫'));
    await flush(tester);
    expect(find.text('创建猫咪目的地'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('默认使用当前猫，切换猫后读取各自规则且仅列出排期类型', (tester) async {
    final container = await mount(
      tester,
      cats: [_cat('a', '花花'), _cat('b', '黑炭')],
      selectedCatId: 'b',
      rules: {
        'b': [_rule(catId: 'b', interval: 45, advance: 5)],
        'a': [_rule(interval: 60, advance: 2, enabled: false)],
      },
    );
    expect(card('b'), findsOneWidget);
    expect(find.text('每 45 天 · 提前 5 天'), findsOneWidget);
    expect(find.text('先记录一次体内驱虫，再计算到期日'), findsOneWidget);
    for (final type in RecordType.values) {
      expect(
        card('b', type),
        type.display == TileDisplayKind.schedule
            ? findsOneWidget
            : findsNothing,
      );
    }
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await flush(tester);
    await tester.tap(find.text('花花').last);
    await flush(tester);
    expect(card('a'), findsOneWidget);
    expect(find.text('每 60 天 · 提前 2 天'), findsOneWidget);
    expect(container.read(selectedCatIdProvider), 'b');
    expect(tester.takeException(), isNull);
  });

  testWidgets('启用的规则显示最近记录和到期状态，关闭的规则保留周期', (tester) async {
    await mount(
      tester,
      rules: {
        'a': [
          _rule(),
          _rule(
            type: RecordType.dewormExternal,
            interval: 45,
            advance: 6,
            enabled: false,
          ),
        ],
      },
      schedule: [
        ReminderScheduleEntry(
          catId: 'a',
          catName: '花花',
          ruleId: 'a-dewormInternal',
          type: RecordType.dewormInternal,
          intervalDays: 90,
          advanceDays: 3,
          latestOccurredAt: DateTime(2026, 9, 1),
        ),
      ],
    );
    expect(find.textContaining('最近记录 2026/9/1'), findsOneWidget);
    expect(find.textContaining('今天到期'), findsOneWidget);
    expect(find.textContaining('2026/11/30'), findsOneWidget);
    expect(find.text('每 45 天 · 提前 6 天'), findsOneWidget);
    expect(
      find.descendant(
        of: card('a', RecordType.dewormExternal),
        matching: find.text('提醒已关闭'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('新增规则使用类型默认周期，校验周期与提前天数后保存', (tester) async {
    final repository = _ReminderRepository();
    await mount(tester, repository: repository);
    await openEditor(tester);
    expect(input(tester, 'reminder-interval'), '90');
    expect(input(tester, 'reminder-advance'), '3');
    await tester.enterText(
      find.byKey(const ValueKey('reminder-interval')),
      '0',
    );
    await save(tester);
    expect(find.text('请输入 1–3650 的整数天数'), findsOneWidget);
    expect(repository.writes, isEmpty);
    await tester.enterText(
      find.byKey(const ValueKey('reminder-interval')),
      '2',
    );
    await save(tester);
    expect(find.text('提前天数须为 0–周期天数的整数'), findsOneWidget);
    expect(repository.writes, isEmpty);
    await tester.enterText(find.byKey(const ValueKey('reminder-advance')), '0');
    await save(tester);
    expect(repository.writes.single, (
      catId: 'a',
      type: RecordType.dewormInternal,
      interval: 2,
      advance: 0,
      enabled: true,
    ));
    expect(find.byKey(const ValueKey('reminder-interval')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('关闭的提醒可编辑配置，行开关则以新的启用状态打开编辑器', (tester) async {
    final repository = _ReminderRepository();
    await mount(
      tester,
      repository: repository,
      rules: {
        'a': [_rule(interval: 45, advance: 5, enabled: false)],
      },
    );
    await openEditor(tester);
    expect(input(tester, 'reminder-interval'), '45');
    expect(input(tester, 'reminder-advance'), '5');
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
    await tester.enterText(
      find.byKey(const ValueKey('reminder-interval')),
      '50',
    );
    await save(tester);
    expect(repository.writes.single.interval, 50);
    expect(repository.writes.single.enabled, isFalse);
    final toggle = find.byKey(const ValueKey('reminder-switch-dewormInternal'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await flush(tester);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );
    await save(tester);
    expect(repository.writes.last.enabled, isTrue);
    expect(repository.writes.last.interval, 45);
    expect(tester.takeException(), isNull);
  });

  testWidgets('保存失败保留输入并允许重试，保存期间只提交一次', (tester) async {
    final repository = _ReminderRepository()..failures = 1;
    await mount(tester, repository: repository);
    await openEditor(tester);
    await tester.enterText(
      find.byKey(const ValueKey('reminder-interval')),
      '19',
    );
    await tester.enterText(find.byKey(const ValueKey('reminder-advance')), '4');
    await save(tester);
    expect(find.text('保存失败，配置已保留，请重试'), findsOneWidget);
    expect(input(tester, 'reminder-interval'), '19');
    expect(input(tester, 'reminder-advance'), '4');
    final pending = Completer<void>();
    repository.pending = pending;
    await save(tester);
    expect(repository.writes, hasLength(2));
    expect(find.text('保存中…'), findsOneWidget);
    final savingButton = find.ancestor(
      of: find.text('保存中…'),
      matching: find.byType(FilledButton),
    );
    expect(tester.widget<FilledButton>(savingButton).onPressed, isNull);
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const ValueKey('reminder-interval')),
          )
          .enabled,
      isFalse,
    );
    await tester.tap(find.text('保存中…'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(repository.writes, hasLength(2));
    await tester.dragFrom(
      tester.getTopLeft(find.byType(BottomSheet)) + const Offset(100, 24),
      const Offset(0, 500),
    );
    await flush(tester);
    await Navigator.of(
      tester.element(find.byKey(const ValueKey('reminder-interval'))),
    ).maybePop();
    await flush(tester);
    expect(find.text('保存中…'), findsOneWidget);
    final cancelButton = find.ancestor(
      of: find.text('取消'),
      matching: find.byType(TextButton),
    );
    expect(tester.widget<TextButton>(cancelButton).onPressed, isNull);
    pending.complete();
    await flush(tester);
    expect(repository.writes.last.interval, 19);
    expect(repository.writes.last.advance, 4);
    expect(find.byKey(const ValueKey('reminder-interval')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('通知权限提示可操作，忙碌期间禁用且开启后可刷新', (tester) async {
    final notifications = _Notifications(
      const NotificationState(supported: true, error: '通知权限未开启，可在系统设置中允许通知'),
    );
    await mount(tester, cats: [], notifications: notifications);
    expect(find.textContaining('电池优化与后台运行限制'), findsOneWidget);
    expect(find.textContaining('通知权限未开启'), findsOneWidget);
    notifications.update(const NotificationState(supported: true, busy: true));
    await tester.pump();
    final enable = find.ancestor(
      of: find.text('开启系统通知'),
      matching: find.byType(FilledButton),
    );
    expect(tester.widget<FilledButton>(enable).onPressed, isNull);
    notifications.update(const NotificationState(supported: true));
    await tester.pump();
    await tester.tap(find.text('开启系统通知'));
    await flush(tester);
    expect(notifications.enableCalls, 1);
    expect(find.text('系统通知已开启'), findsOneWidget);
    await tester.tap(find.text('刷新通知状态'));
    await flush(tester);
    expect(notifications.refreshCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('全局通知关闭时不冒充已开启，也不提供系统权限请求', (tester) async {
    final notifications = _Notifications(
      const NotificationState(supported: true, granted: true),
    );
    final settings = MemoryAppSettingsRepository()
      ..value = const AppSettings(systemNotificationsEnabled: false);
    await mount(
      tester,
      cats: [],
      notifications: notifications,
      settingsRepository: settings,
    );
    expect(find.text('系统通知开关已关闭'), findsOneWidget);
    expect(find.textContaining('应用内提醒仍会显示'), findsOneWidget);
    expect(find.text('系统通知已开启'), findsNothing);
    expect(find.text('开启系统通知'), findsNothing);
    expect(find.text('刷新通知状态'), findsNothing);
    expect(find.text('重试取消系统通知'), findsNothing);
    expect(notifications.enableCalls, 0);
    await tester.tap(find.text('前往设置'));
    await flush(tester);
    expect(find.text('设置目的地'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('通知开关关闭时仍显示取消失败，忙碌期间禁用重试并可恢复', (tester) async {
    const failure = '通知取消失败，现有系统通知可能仍会送达，请重试';
    final notifications = _Notifications(
      const NotificationState(supported: true, granted: true, error: failure),
    )..refreshedState = const NotificationState(supported: true, granted: true);
    final settings = MemoryAppSettingsRepository()
      ..value = const AppSettings(systemNotificationsEnabled: false);
    await mount(
      tester,
      cats: [],
      notifications: notifications,
      settingsRepository: settings,
    );
    expect(find.text('系统通知开关已关闭'), findsOneWidget);
    expect(find.text(failure), findsOneWidget);
    expect(find.text('系统通知已关闭'), findsNothing);
    expect(find.text('开启系统通知'), findsNothing);
    final retry = find.byKey(
      const ValueKey('reminder-retry-cancel-notifications'),
    );
    expect(tester.widget<OutlinedButton>(retry).onPressed, isNotNull);
    notifications.update(
      const NotificationState(
        supported: true,
        granted: true,
        busy: true,
        error: failure,
      ),
    );
    await tester.pump();
    expect(tester.widget<OutlinedButton>(retry).onPressed, isNull);
    expect(find.text('正在更新系统通知状态…'), findsOneWidget);
    expect(find.text(failure), findsOneWidget);
    notifications.update(
      const NotificationState(supported: true, granted: true, error: failure),
    );
    await tester.pump();
    await tester.tap(retry);
    await flush(tester);
    expect(notifications.refreshCalls, 1);
    expect(notifications.enableCalls, 0);
    expect(find.text(failure), findsNothing);
    expect(find.text('重试取消系统通知'), findsNothing);
    expect(find.text('系统通知开关已关闭'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('通知设置载入完成前不宣称开启，读取失败可重新读取', (tester) async {
    final loading = Completer<AppSettings>();
    final settings = _SettingsRepository()..loading = loading;
    await mount(
      tester,
      cats: [],
      notifications: _Notifications(
        const NotificationState(supported: true, granted: true),
      ),
      settingsRepository: settings,
    );
    expect(find.text('正在读取通知设置…'), findsOneWidget);
    expect(find.text('系统通知已开启'), findsNothing);
    loading.completeError(StateError('settings unavailable'));
    await flush(tester);
    expect(find.text('通知设置暂时读取失败，请重试'), findsOneWidget);
    expect(find.text('开启系统通知'), findsNothing);
    settings.loading = null;
    settings.value = const AppSettings(systemNotificationsEnabled: false);
    await tester.tap(find.text('重新读取通知设置'));
    await flush(tester);
    expect(find.text('系统通知开关已关闭'), findsOneWidget);
    expect(find.text('通知设置暂时读取失败，请重试'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('规则读取失败可重试，随后可打开编辑器', (tester) async {
    var reads = 0;
    await mount(
      tester,
      rulesStream: (_, _) => ++reads == 1
          ? Stream.error(StateError('rules failed'))
          : Stream.value([_rule()]),
    );
    expect(find.text('暂时读取失败，请重试'), findsOneWidget);
    await tester.ensureVisible(find.text('重试'));
    await tester.tap(find.text('重试'));
    await flush(tester);
    expect(reads, 2);
    await openEditor(tester);
    expect(find.text('体内驱虫提醒'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320宽两倍字体时页面与编辑器可滚动保存', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _ReminderRepository();
    await mount(tester, repository: repository, textScale: 2);
    expect(tester.takeException(), isNull);
    await openEditor(tester);
    expect(tester.takeException(), isNull);
    await save(tester);
    expect(repository.writes, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('直接进入提醒页时返回按钮仍能回首页', (tester) async {
    await mount(tester, cats: []);
    await tester.tap(find.byTooltip('返回'));
    await flush(tester);
    expect(find.text('首页目的地'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

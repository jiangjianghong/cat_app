import 'dart:async';

import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/models/reminder_schedule.dart';
import 'package:cat_app/data/services/local_notification_gateway.dart';
import 'package:cat_app/features/reminders/reminder_providers.dart';
import 'package:cat_app/features/settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_preferences.dart';

final now = DateTime(2026, 11, 30, 8);
ReminderScheduleEntry entry({
  String id = 'rule',
  String catId = 'cat',
  DateTime? last,
}) => ReminderScheduleEntry(
  catId: catId,
  catName: '咕噜',
  ruleId: id,
  type: RecordType.bath,
  intervalDays: 30,
  advanceDays: 3,
  latestOccurredAt: last,
);
Future<void> flush() async {
  for (int index = 0; index < 12; index++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('无记录不调度，最近日期优先，通知时刻均晚于当前且路由安全编码', () {
    final notifications = planReminderNotifications([
      entry(id: 'none'),
      entry(id: 'later', last: now),
      entry(id: 'due', catId: 'cat /中文', last: DateTime(2026, 10, 31)),
    ], now);
    expect(notifications, hasLength(2));
    expect(notifications.first.scheduledAt, DateTime(2026, 11, 30, 9));
    expect(notifications.first.body, contains('今天到期'));
    expect(
      notifications.first.route,
      '/cats/cat%20%2F%E4%B8%AD%E6%96%87/records/bath',
    );
    expect(
      notifications.every((item) => item.scheduledAt.isAfter(now)),
      isTrue,
    );
    expect(notifications.map((item) => item.id).toSet(), hasLength(2));
  });

  test('待调度通知限制60条且同日期按规则稳定排序', () {
    final notifications = planReminderNotifications([
      for (int index = 69; index >= 0; index--)
        entry(
          id: 'rule-${index.toString().padLeft(2, '0')}',
          catId: '$index',
          last: now,
        ),
    ], now);
    expect(notifications, hasLength(60));
    expect(notifications.first.route, '/cats/0/records/bath');
    expect(notifications.last.route, '/cats/59/records/bath');
  });

  late FakeGateway gateway;
  late StreamController<List<ReminderScheduleEntry>> stream;
  late ProviderContainer container;
  setUp(() {
    gateway = FakeGateway();
    stream = StreamController<List<ReminderScheduleEntry>>();
    container = ProviderContainer(
      overrides: [
        appSettingsRepositoryProvider.overrideWithValue(
          MemoryAppSettingsRepository(),
        ),
        notificationGatewayProvider.overrideWithValue(gateway),
        reminderClockProvider.overrideWithValue(now),
        reminderScheduleProvider.overrideWith((ref) => stream.stream),
      ],
    );
    container.listen(notificationControllerProvider, (_, _) {});
  });
  tearDown(() async {
    container.dispose();
    await stream.close();
  });

  test('启动只查询权限，启用后调度并响应记录变化和规则关闭', () async {
    stream.add([entry(last: now)]);
    await flush();
    expect(gateway.permissionCalls, 0);
    expect(container.read(notificationControllerProvider).granted, isFalse);
    await container.read(notificationControllerProvider.notifier).enable();
    await flush();
    expect(gateway.permissionCalls, 1);
    expect(container.read(notificationControllerProvider).granted, isTrue);
    expect(gateway.replacements.last, hasLength(1));
    stream.add([entry(last: now.add(const Duration(days: 1)))]);
    await flush();
    expect(
      gateway.replacements.last.single.scheduledAt,
      DateTime(2026, 12, 28, 9),
    );
    stream.add([]);
    await flush();
    expect(gateway.replacements.last, isEmpty);
  });

  test('重复点击只请求一次，拒绝权限不影响应用内规则', () async {
    stream.add([entry(last: now)]);
    await flush();
    gateway.permissionResult = Completer<bool>();
    final controller = container.read(notificationControllerProvider.notifier);
    final first = controller.enable();
    await flush();
    await controller.enable();
    expect(gateway.permissionCalls, 1);
    gateway.permissionResult!.complete(false);
    await first;
    expect(
      container.read(notificationControllerProvider).error,
      contains('系统设置'),
    );
    expect(container.read(reminderScheduleProvider).requireValue, hasLength(1));
    expect(gateway.replacements.last, isEmpty);
  });

  test('通知总开关清空排期，重新开启后使用已保存时刻', () async {
    gateway.allowed = true;
    stream.add([entry(last: now)]);
    await container.read(notificationControllerProvider.notifier).refresh();
    await flush();
    expect(gateway.replacements.last.single.scheduledAt.hour, 9);
    final settings = container.read(appSettingsProvider.notifier);
    await settings.setNotificationTime(const TimeOfDay(hour: 10, minute: 45));
    await flush();
    expect(gateway.replacements.last.single.scheduledAt.hour, 10);
    expect(gateway.replacements.last.single.scheduledAt.minute, 45);
    await settings.setSystemNotificationsEnabled(false);
    await flush();
    expect(gateway.replacements.last, isEmpty);
    expect(container.read(reminderScheduleProvider).requireValue, hasLength(1));
    await settings.setSystemNotificationsEnabled(true);
    await flush();
    expect(gateway.replacements.last, hasLength(1));
    expect(gateway.replacements.last.single.scheduledAt.hour, 10);
    expect(gateway.permissionCalls, 0);
  });

  test('关闭通知不依赖首次数据库读取且失败后可重试', () async {
    await flush();
    final settings = container.read(appSettingsProvider.notifier);
    gateway.failReplace = true;
    await settings.setSystemNotificationsEnabled(false);
    await flush();
    expect(
      container.read(notificationControllerProvider).error,
      contains('取消失败'),
    );
    gateway.failReplace = false;
    await container.read(notificationControllerProvider.notifier).refresh();
    await flush();
    expect(gateway.replacements.last, isEmpty);
    expect(container.read(notificationControllerProvider).error, isNull);
    expect(gateway.permissionCalls, 0);
  });

  test('数据库读取失败仍能关闭通知，开启时不会用空快照清除排期', () async {
    await flush();
    stream.addError(StateError('database unavailable'));
    await flush();
    final controller = container.read(notificationControllerProvider.notifier);
    final before = gateway.replacements.length;
    await controller.refresh();
    await flush();
    expect(gateway.replacements, hasLength(before));
    await container
        .read(appSettingsProvider.notifier)
        .setSystemNotificationsEnabled(false);
    await flush();
    expect(gateway.replacements, hasLength(before + 1));
    expect(gateway.replacements.last, isEmpty);
  });

  test('调度失败显示可重试错误，刷新恢复且不申请权限', () async {
    await flush();
    gateway.allowed = true;
    gateway.failReplace = true;
    stream.add([entry(last: now)]);
    await container.read(notificationControllerProvider.notifier).refresh();
    await flush();
    expect(
      container.read(notificationControllerProvider).error,
      contains('重排失败'),
    );
    gateway.failReplace = false;
    await container.read(notificationControllerProvider.notifier).refresh();
    await flush();
    expect(container.read(notificationControllerProvider).error, isNull);
    expect(gateway.replacements.last, hasLength(1));
    expect(gateway.permissionCalls, 0);
  });

  test('较旧权限查询迟到时不会覆盖新的权限状态', () async {
    await flush();
    stream.add([entry(last: now)]);
    await flush();
    final pending = Completer<bool>();
    gateway.initializationResult = pending;
    final controller = container.read(notificationControllerProvider.notifier);
    final first = controller.refresh();
    await flush();
    gateway.allowed = true;
    await controller.refresh();
    await flush();
    expect(container.read(notificationControllerProvider).granted, isTrue);
    pending.complete(false);
    await first;
    await flush();
    expect(container.read(notificationControllerProvider).granted, isTrue);
    expect(gateway.replacements.last, hasLength(1));
  });

  test('开启时初始化暂时失败，下一次点击可重新初始化并申请权限', () async {
    stream.add([entry(last: now)]);
    await flush();
    gateway.initializationFailures = 1;
    final controller = container.read(notificationControllerProvider.notifier);
    await controller.enable();
    expect(
      container.read(notificationControllerProvider).error,
      contains('申请失败'),
    );
    expect(gateway.permissionCalls, 0);
    await controller.enable();
    await flush();
    expect(gateway.permissionCalls, 1);
    expect(container.read(notificationControllerProvider).granted, isTrue);
    expect(container.read(notificationControllerProvider).busy, isFalse);
    expect(container.read(notificationControllerProvider).error, isNull);
    expect(gateway.replacements.last, hasLength(1));
  });

  test('旧批次失败仍处理期间的新快照，刷新并发结束后恢复按钮', () async {
    await flush();
    gateway.allowed = true;
    final controller = container.read(notificationControllerProvider.notifier);
    await controller.refresh();
    final pending = Completer<void>();
    gateway.replaceResult = pending;
    stream.add([entry(last: now)]);
    await flush();
    expect(container.read(notificationControllerProvider).busy, isTrue);
    await controller.refresh();
    stream.add([entry(last: now.add(const Duration(days: 1)))]);
    await flush();
    pending.completeError(StateError('old batch failed'));
    await flush();
    expect(
      gateway.replacements.last.single.scheduledAt,
      DateTime(2026, 12, 28, 9),
    );
    expect(container.read(notificationControllerProvider).busy, isFalse);
    expect(container.read(notificationControllerProvider).error, isNull);
  });
}

class FakeGateway implements ReminderNotificationGateway {
  bool allowed = false;
  bool failReplace = false;
  int initializationFailures = 0;
  int permissionCalls = 0;
  Completer<bool>? permissionResult;
  Completer<bool>? initializationResult;
  Completer<void>? replaceResult;
  final replacements = <List<ReminderNotification>>[];
  @override
  bool get supported => true;
  @override
  Future<bool> initialize(void Function(String route) onOpen) async {
    if (initializationFailures > 0) {
      initializationFailures--;
      throw StateError('temporary initialization failure');
    }
    final pending = initializationResult;
    initializationResult = null;
    return pending?.future ?? allowed;
  }

  @override
  Future<bool> requestPermission() async {
    permissionCalls++;
    allowed = await (permissionResult?.future ?? Future.value(true));
    return allowed;
  }

  @override
  Future<void> replace(List<ReminderNotification> notifications) async {
    final pending = replaceResult;
    replaceResult = null;
    await pending?.future;
    if (failReplace) throw StateError('system unavailable');
    replacements.add(List.of(notifications));
  }
}

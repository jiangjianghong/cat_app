import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/date_x.dart';
import '../../data/db/database.dart';
import '../../data/models/reminder_schedule.dart';
import '../../data/providers.dart';
import '../../data/services/local_notification_gateway.dart';
import '../settings/app_settings.dart';

final reminderScheduleProvider = StreamProvider<List<ReminderScheduleEntry>>(
  (ref) => ref.watch(reminderRepositoryProvider).watchSchedule(),
  retry: retryDatabaseRead,
);

final reminderRulesProvider = StreamProvider.autoDispose
    .family<List<ReminderRule>, String>(
      (ref, catId) =>
          ref.watch(reminderRepositoryProvider).watchAllForCat(catId),
      retry: retryDatabaseRead,
    );

// Refresh date-dependent labels while the app stays open across midnight.
final reminderClockProvider = Provider<DateTime>((ref) {
  final timer = Timer(const Duration(minutes: 1), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return DateTime.now();
});

final notificationGatewayProvider = Provider<ReminderNotificationGateway>(
  (ref) => LocalReminderNotificationGateway(),
);

class NotificationRoute extends Notifier<String?> {
  @override
  String? build() => null;
  void open(String route) {
    state = null;
    state = route;
  }
}

final notificationRouteProvider = NotifierProvider<NotificationRoute, String?>(
  NotificationRoute.new,
);

class NotificationState {
  const NotificationState({
    this.supported = false,
    this.granted = false,
    this.busy = false,
    this.error,
  });
  final bool supported;
  final bool granted;
  final bool busy;
  final String? error;
}

/// Cap pending requests below iOS's 64-request limit; in-app reminders stay complete.
List<ReminderNotification> planReminderNotifications(
  List<ReminderScheduleEntry> entries,
  DateTime now, {
  int maxCount = 60,
  int hour = 9,
  int minute = 0,
}) {
  final planned = <({ReminderScheduleEntry entry, DateTime at})>[];
  for (final entry in entries) {
    final at = entry.notificationAt(now, hour: hour, minute: minute);
    if (at != null) planned.add((entry: entry, at: at));
  }
  planned.sort((a, b) {
    final time = a.at.compareTo(b.at);
    return time != 0 ? time : a.entry.ruleId.compareTo(b.entry.ruleId);
  });
  return [
    for (int index = 0; index < planned.length && index < maxCount; index++)
      ReminderNotification(
        id: 1000 + index,
        title:
            '${planned[index].entry.catName}的${planned[index].entry.type.label}提醒',
        body:
            '${formatCountdown(planned[index].entry.daysRemaining(planned[index].at)!)}，记得安排并记录。',
        scheduledAt: planned[index].at,
        route:
            '/cats/${Uri.encodeComponent(planned[index].entry.catId)}/records/${planned[index].entry.type.storageKey}',
      ),
  ];
}

class NotificationController extends Notifier<NotificationState> {
  late ReminderNotificationGateway _gateway;
  int _permissionRevision = 0;
  bool _permissionChecked = false;
  bool _syncing = false;
  bool _dirty = false;
  bool _permissionRequest = false;

  @override
  NotificationState build() {
    _gateway = ref.watch(notificationGatewayProvider);
    ref.listen(reminderScheduleProvider, (_, next) {
      if (next.hasValue) unawaited(_sync());
    });
    ref.listen(appSettingsProvider, (_, next) {
      if (next.hasValue) unawaited(_sync());
    });
    ref.listen(reminderClockProvider, (before, after) {
      if (before != null &&
          (daysBetween(before, after) != 0 ||
              before.timeZoneOffset != after.timeZoneOffset)) {
        ref.invalidate(localDayProvider);
        unawaited(refresh());
      }
    });
    unawaited(Future<void>.microtask(refresh));
    return NotificationState(supported: _gateway.supported);
  }

  Future<bool> _initialize() {
    // The gateway shares plugin initialization itself. Permission queries must
    // remain fresh when the app returns from system settings.
    return _gateway.initialize((route) {
      if (ref.mounted) ref.read(notificationRouteProvider.notifier).open(route);
    });
  }

  Future<void> refresh() async {
    if (!ref.mounted || _permissionRequest) return;
    final revision = ++_permissionRevision;
    try {
      final granted = await _initialize();
      if (!ref.mounted || revision != _permissionRevision) return;
      _permissionChecked = true;
      state = NotificationState(
        supported: _gateway.supported,
        granted: granted,
        busy: _syncing,
      );
      // Query again on resume, so changes in system settings are reflected.
      await _sync();
    } catch (_) {
      if (ref.mounted && revision == _permissionRevision) {
        state = NotificationState(
          supported: _gateway.supported,
          error: '系统通知暂不可用，请重试',
        );
      }
    }
  }

  Future<void> enable() async {
    if (!ref.mounted ||
        _permissionRequest ||
        state.busy ||
        !_gateway.supported) {
      return;
    }
    _permissionRequest = true;
    _permissionRevision++;
    state = NotificationState(
      supported: true,
      granted: state.granted,
      busy: true,
    );
    try {
      await _initialize();
      final granted = await _gateway.requestPermission();
      if (!ref.mounted) return;
      _permissionChecked = true;
      state = NotificationState(
        supported: true,
        granted: granted,
        busy: true,
        error: granted ? null : '通知权限未开启，可在系统设置中允许通知',
      );
      await _sync();
    } catch (_) {
      if (ref.mounted) {
        state = const NotificationState(supported: true, error: '通知权限申请失败，请重试');
      }
    } finally {
      _permissionRequest = false;
      if (ref.mounted) {
        state = NotificationState(
          supported: state.supported,
          granted: state.granted,
          busy: _syncing,
          error: state.error,
        );
      }
    }
  }

  Future<void> _sync() async {
    if (!ref.mounted || !_gateway.supported) return;
    _dirty = true;
    if (_syncing) return;
    _syncing = true;
    state = NotificationState(
      supported: state.supported,
      granted: state.granted,
      busy: true,
      error: state.error,
    );
    try {
      await ref.read(appSettingsProvider.future);
      if (!ref.mounted) return;
      final initRevision = _permissionRevision;
      final granted = await _initialize();
      if (!ref.mounted) return;
      if (!_permissionRequest && initRevision == _permissionRevision) {
        _permissionChecked = true;
        if (state.granted != granted) {
          state = NotificationState(
            supported: state.supported,
            granted: granted,
            busy: true,
            error: granted && state.error == '系统通知暂不可用，请重试'
                ? null
                : state.error,
          );
        }
      }
      while (_dirty && ref.mounted) {
        _dirty = false;
        final settings = ref.read(appSettingsProvider).requireValue;
        final snapshot = ref.read(reminderScheduleProvider);
        // Turning notifications off must clear old requests even when the DB
        // is loading or unavailable. Enabled scheduling still needs good data.
        if (settings.systemNotificationsEnabled &&
            (!snapshot.hasValue || !_permissionChecked)) {
          continue;
        }
        // Refresh the cached minute clock so live replans never lag past a
        // target notification minute (constant overrides in tests stay intact).
        ref.invalidate(reminderClockProvider);
        final DateTime now = ref.read(reminderClockProvider);
        final notifications =
            state.granted && settings.systemNotificationsEnabled
            ? planReminderNotifications(
                snapshot.requireValue,
                now,
                hour: settings.notificationHour,
                minute: settings.notificationMinute,
              )
            : <ReminderNotification>[];
        try {
          await _gateway.replace(notifications);
          if (ref.mounted &&
              (!settings.systemNotificationsEnabled ||
                  state.error == '通知重排失败，应用内待办仍可使用，请重试' ||
                  state.error == '通知取消失败，现有系统通知可能仍会送达，请重试')) {
            state = NotificationState(
              supported: state.supported,
              granted: state.granted,
              busy: true,
            );
          }
        } catch (_) {
          if (ref.mounted) {
            state = NotificationState(
              supported: state.supported,
              granted: state.granted,
              busy: true,
              error: settings.systemNotificationsEnabled
                  ? '通知重排失败，应用内待办仍可使用，请重试'
                  : '通知取消失败，现有系统通知可能仍会送达，请重试',
            );
          }
          // A newer DB snapshot must still be consumed if this batch failed.
          // Without a new snapshot, leave the error visible for an explicit retry.
        }
      }
    } catch (_) {
      if (ref.mounted) {
        state = NotificationState(
          supported: state.supported,
          granted: state.granted,
          error: '通知重排失败，应用内待办仍可使用，请重试',
        );
      }
    } finally {
      _syncing = false;
      if (ref.mounted) {
        state = NotificationState(
          supported: state.supported,
          granted: state.granted,
          busy: _permissionRequest,
          error: state.error,
        );
      }
    }
  }
}

final notificationControllerProvider =
    NotifierProvider<NotificationController, NotificationState>(
      NotificationController.new,
    );

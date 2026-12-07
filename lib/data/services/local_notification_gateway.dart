import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/record_type.dart';

@immutable
class ReminderNotification {
  const ReminderNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.scheduledAt,
    required this.route,
  });

  final int id;
  final String title;
  final String body;
  final DateTime scheduledAt;
  final String route;
}

abstract class ReminderNotificationGateway {
  bool get supported;

  /// Initializes without prompting and returns the current permission state.
  Future<bool> initialize(void Function(String route) onOpen);

  Future<bool> requestPermission();

  /// Replaces this feature's pending notifications, preserving other features.
  Future<void> replace(List<ReminderNotification> notifications);
}

const String _payloadPrefix = 'cat-reminder:';

/// Only notification routes into a known record type can enter the app router.
String? reminderRouteFromPayload(String? payload) {
  if (payload == null || !payload.startsWith(_payloadPrefix)) return null;
  try {
    final String route = payload.substring(_payloadPrefix.length);
    if (RegExp(r'%(?![0-9a-fA-F]{2})').hasMatch(route)) return null;
    final Uri uri = Uri.parse(route);
    if (uri.hasScheme ||
        uri.hasAuthority ||
        uri.hasQuery ||
        uri.hasFragment ||
        !uri.path.startsWith('/')) {
      return null;
    }
    final List<String> segments = uri.pathSegments;
    if (segments.length != 4 ||
        segments[0] != 'cats' ||
        segments[2] != 'records') {
      return null;
    }
    final String catId = segments[1];
    if (catId.isEmpty ||
        catId != catId.trim() ||
        catId == '.' ||
        catId == '..' ||
        RegExp(r'[/\\\x00-\x1f]').hasMatch(catId)) {
      return null;
    }
    final RecordType? type = RecordType.fromStorageKey(segments[3]);
    if (type == null) return null;
    return '/cats/${Uri.encodeComponent(catId)}/records/${type.storageKey}';
  } on FormatException {
    return null;
  }
}

class LocalReminderNotificationGateway implements ReminderNotificationGateway {
  LocalReminderNotificationGateway({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  void Function(String route)? _onOpen;
  Future<void>? _initialization;
  Future<void> _replacement = Future<void>.value();
  bool _initialized = false;

  @override
  bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  Future<bool> initialize(void Function(String route) onOpen) async {
    _onOpen = onOpen;
    if (!supported) return false;
    try {
      await (_initialization ??= _initializePlugin());
    } on Object {
      _initialization = null;
      rethrow;
    }
    return _hasPermission();
  }

  Future<void> _initializePlugin() async {
    tzdata.initializeTimeZones();
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        iOS: darwin,
        macOS: darwin,
      ),
      onDidReceiveNotificationResponse: (response) =>
          _openPayload(response.payload),
    );
    final NotificationAppLaunchDetails? launch = await _plugin
        .getNotificationAppLaunchDetails();
    _initialized = true;
    if (launch?.didNotificationLaunchApp == true) {
      _openPayload(launch?.notificationResponse?.payload);
    }
  }

  void _openPayload(String? payload) {
    final String? route = reminderRouteFromPayload(payload);
    if (route != null) _onOpen?.call(route);
  }

  Future<bool> _hasPermission() async {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin
                >()
                ?.areNotificationsEnabled() ??
            false;
      case TargetPlatform.iOS:
        final iosPermissions = await _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.checkPermissions();
        return iosPermissions?.isEnabled ?? false;
      case TargetPlatform.macOS:
        final macPermissions = await _plugin
            .resolvePlatformSpecificImplementation<
              MacOSFlutterLocalNotificationsPlugin
            >()
            ?.checkPermissions();
        return macPermissions?.isEnabled ?? false;
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
      case TargetPlatform.windows:
        return false;
    }
  }

  @override
  Future<bool> requestPermission() async {
    if (!supported) return false;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin
                >()
                ?.requestNotificationsPermission() ??
            false;
      case TargetPlatform.iOS:
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  IOSFlutterLocalNotificationsPlugin
                >()
                ?.requestPermissions(alert: true, badge: true, sound: true) ??
            false;
      case TargetPlatform.macOS:
        return await _plugin
                .resolvePlatformSpecificImplementation<
                  MacOSFlutterLocalNotificationsPlugin
                >()
                ?.requestPermissions(alert: true, badge: true, sound: true) ??
            false;
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
      case TargetPlatform.windows:
        return false;
    }
  }

  @override
  Future<void> replace(List<ReminderNotification> notifications) {
    if (!supported) return Future<void>.value();
    final snapshot = List<ReminderNotification>.of(notifications);
    final Future<void> next = _replacement.then((_) => _replace(snapshot));
    // A failed operation reaches its caller without blocking later replans.
    _replacement = next.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return next;
  }

  Future<void> _replace(List<ReminderNotification> notifications) async {
    final Future<void>? initialization = _initialization;
    if (initialization != null) await initialization;
    if (!_initialized) throw StateError('Initialize notifications first');
    final ids = <int>{};
    for (final notification in notifications) {
      if (notification.id < 0 ||
          notification.id > 0x7fffffff ||
          !ids.add(notification.id) ||
          reminderRouteFromPayload('$_payloadPrefix${notification.route}') ==
              null) {
        throw ArgumentError.value(notification, 'notifications');
      }
    }
    final pending = await _plugin.pendingNotificationRequests();
    final foreignIds = {
      for (final request in pending)
        if (!(request.payload?.startsWith(_payloadPrefix) ?? false)) request.id,
    };
    if (ids.any(foreignIds.contains)) {
      throw StateError('A notification ID is already used by another feature');
    }
    for (final request in pending) {
      if (request.payload?.startsWith(_payloadPrefix) ?? false) {
        await _plugin.cancel(request.id);
      }
    }
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'cat_care_reminders',
        '猫咪照护提醒',
        channelDescription: '按猫咪的周期规则提醒日常照护',
        icon: 'ic_notification',
      ),
      iOS: DarwinNotificationDetails(threadIdentifier: 'cat-reminders'),
      macOS: DarwinNotificationDetails(threadIdentifier: 'cat-reminders'),
    );
    Object? firstScheduleError;
    StackTrace? firstScheduleStack;
    for (final notification in notifications) {
      // Skip items whose boundary second elapsed while cancelling old ones.
      if (!notification.scheduledAt.isAfter(DateTime.now())) continue;
      try {
        await _plugin.zonedSchedule(
          notification.id,
          notification.title,
          notification.body,
          tz.TZDateTime.from(notification.scheduledAt, tz.UTC),
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: '$_payloadPrefix${notification.route}',
        );
      } catch (error, stackTrace) {
        firstScheduleError ??= error;
        firstScheduleStack ??= stackTrace;
      }
    }
    if (firstScheduleError != null) {
      Error.throwWithStackTrace(firstScheduleError, firstScheduleStack!);
    }
  }
}

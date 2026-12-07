import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/services/local_notification_gateway.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('notification payload accepts only a known record route', () {
    for (final type in RecordType.values) {
      final route = '/cats/cat-1/records/${type.storageKey}';
      expect(reminderRouteFromPayload('cat-reminder:$route'), route);
    }
    expect(
      reminderRouteFromPayload('cat-reminder:/cats/%E7%8C%AB/records/weight'),
      '/cats/%E7%8C%AB/records/weight',
    );
    for (final payload in <String?>[
      null,
      '',
      '/cats/cat-1/records/weight',
      'other:/cats/cat-1/records/weight',
      'cat-reminder:https://example.com/cats/cat-1/records/weight',
      'cat-reminder://example.com/cats/cat-1/records/weight',
      'cat-reminder:cats/cat-1/records/weight',
      'cat-reminder:/cats//records/weight',
      'cat-reminder:/cats/cat-1/records/unknown',
      'cat-reminder:/cats/cat-1/records/weight/extra',
      'cat-reminder:/cats/cat-1/records/weight?delete=true',
      'cat-reminder:/cats/cat-1/records/weight#anything',
      'cat-reminder:/cats/%2e%2e/records/weight',
      'cat-reminder:/cats/%2Foutside/records/weight',
      'cat-reminder:/cats/%5Coutside/records/weight',
      'cat-reminder:/cats/%00/records/weight',
      'cat-reminder:/cats/%/records/weight',
    ]) {
      expect(reminderRouteFromPayload(payload), isNull, reason: payload);
    }
  });

  test(
    'unsupported desktop platforms do not touch the native plugin',
    () async {
      for (final platform in [
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.fuchsia,
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        final plugin = _Plugin();
        final gateway = LocalReminderNotificationGateway(plugin: plugin);
        expect(gateway.supported, isFalse);
        expect(await gateway.initialize((_) {}), isFalse);
        expect(await gateway.requestPermission(), isFalse);
        await gateway.replace([_notification()]);
        expect(plugin.initializeCalls, 0);
        expect(plugin.pendingCalls, 0);
        expect(plugin.scheduled, isEmpty);
        expect(plugin.android.requestCalls, 0);
      }
    },
  );

  test(
    'Android initialization checks permission without requesting it',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final plugin = _Plugin();
      final gateway = LocalReminderNotificationGateway(plugin: plugin);
      expect(gateway.supported, isTrue);
      expect(await gateway.initialize((_) {}), isTrue);
      expect(plugin.settings!.android!.defaultIcon, 'ic_notification');
      expect(plugin.android.requestCalls, 0);
      plugin.android.enabled = false;
      expect(await gateway.initialize((_) {}), isFalse);
      expect(plugin.initializeCalls, 1);
      expect(await gateway.requestPermission(), isFalse);
      expect(plugin.android.requestCalls, 1);
    },
  );

  test('Darwin initialization defers every prompt until requested', () async {
    for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
      debugDefaultTargetPlatformOverride = platform;
      final plugin = _Plugin()..initializeResult = false;
      final gateway = LocalReminderNotificationGateway(plugin: plugin);
      expect(await gateway.initialize((_) {}), isFalse);
      final settings = platform == TargetPlatform.iOS
          ? plugin.settings!.iOS!
          : plugin.settings!.macOS!;
      expect(settings.requestAlertPermission, isFalse);
      expect(settings.requestBadgePermission, isFalse);
      expect(settings.requestSoundPermission, isFalse);
      expect(plugin.ios.requestCalls, 0);
      expect(plugin.mac.requestCalls, 0);
      plugin.ios.enabled = true;
      plugin.mac.enabled = true;
      expect(await gateway.initialize((_) {}), isTrue);
      expect(plugin.initializeCalls, 1);
      expect(await gateway.requestPermission(), isTrue);
      expect(plugin.ios.requestCalls + plugin.mac.requestCalls, 1);
    }
  });

  test(
    'cold launch and active notification taps use validated routes',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final plugin = _Plugin()
        ..launch = NotificationAppLaunchDetails(
          true,
          notificationResponse: _response(
            'cat-reminder:/cats/cat-1/records/bath',
          ),
        );
      final opened = <String>[];
      final gateway = LocalReminderNotificationGateway(plugin: plugin);
      await gateway.initialize(opened.add);
      await gateway.initialize(opened.add);
      plugin.onResponse!(_response('cat-reminder:/cats/cat-2/records/vaccine'));
      plugin.onResponse!(_response('cat-reminder:https://example.com'));
      plugin.onResponse!(_response('other:/cats/cat-1/records/bath'));
      expect(opened, [
        '/cats/cat-1/records/bath',
        '/cats/cat-2/records/vaccine',
      ]);
    },
  );

  test(
    'replacement cancels only reminders and keeps the exact UTC instant',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final plugin = _Plugin()
        ..pending = const [
          PendingNotificationRequest(1, '', '', 'cat-reminder:/old'),
          PendingNotificationRequest(2, '', '', 'cat-reminder:/other-old'),
          PendingNotificationRequest(9, '', '', 'other-feature:payload'),
          PendingNotificationRequest(10, '', '', null),
        ];
      final gateway = LocalReminderNotificationGateway(plugin: plugin);
      await gateway.initialize((_) {});
      final notification = _notification();
      await gateway.replace([notification]);
      expect(plugin.cancelled, [1, 2]);
      expect(plugin.scheduled, hasLength(1));
      final scheduled = plugin.scheduled.single;
      expect(scheduled.id, notification.id);
      expect(scheduled.date.location, tz.UTC);
      expect(
        scheduled.date.millisecondsSinceEpoch,
        notification.scheduledAt.millisecondsSinceEpoch,
      );
      expect(scheduled.mode, AndroidScheduleMode.inexactAllowWhileIdle);
      expect(scheduled.payload, 'cat-reminder:${notification.route}');
      expect(scheduled.details.android!.channelId, 'cat_care_reminders');
    },
  );

  test(
    'bad replacements leave pending requests intact and permit retry',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final plugin = _Plugin()
        ..pending = const [
          PendingNotificationRequest(1, '', '', 'cat-reminder:/old'),
          PendingNotificationRequest(9, '', '', 'other-feature:payload'),
        ];
      final gateway = LocalReminderNotificationGateway(plugin: plugin);
      await gateway.initialize((_) {});
      await expectLater(
        gateway.replace([_notification(route: 'https://example.com')]),
        throwsArgumentError,
      );
      await expectLater(
        gateway.replace([_notification(id: 9)]),
        throwsStateError,
      );
      expect(plugin.cancelled, isEmpty);
      expect(plugin.scheduled, isEmpty);
      await gateway.replace([_notification()]);
      expect(plugin.cancelled, [1]);
      expect(plugin.scheduled, hasLength(1));
    },
  );
}

ReminderNotification _notification({
  int id = 3,
  String route = '/cats/cat-1/records/bath',
}) => ReminderNotification(
  id: id,
  title: '咕噜的洗澡提醒',
  body: '该给咕噜洗澡了',
  scheduledAt: DateTime(2030, 3, 30, 9),
  route: route,
);

NotificationResponse _response(String payload) => NotificationResponse(
  notificationResponseType: NotificationResponseType.selectedNotification,
  payload: payload,
);

class _Scheduled {
  const _Scheduled(this.id, this.date, this.details, this.mode, this.payload);
  final int id;
  final tz.TZDateTime date;
  final NotificationDetails details;
  final AndroidScheduleMode mode;
  final String? payload;
}

class _Plugin extends Fake implements FlutterLocalNotificationsPlugin {
  final android = _Android();
  final ios = _IOS();
  final mac = _Mac();
  int initializeCalls = 0;
  bool initializeResult = true;
  int pendingCalls = 0;
  InitializationSettings? settings;
  DidReceiveNotificationResponseCallback? onResponse;
  NotificationAppLaunchDetails launch = const NotificationAppLaunchDetails(
    false,
  );
  List<PendingNotificationRequest> pending = [];
  final cancelled = <int>[];
  final scheduled = <_Scheduled>[];

  @override
  T? resolvePlatformSpecificImplementation<
    T extends FlutterLocalNotificationsPlatform
  >() {
    if (T == AndroidFlutterLocalNotificationsPlugin) return android as T;
    if (T == IOSFlutterLocalNotificationsPlugin) return ios as T;
    if (T == MacOSFlutterLocalNotificationsPlugin) return mac as T;
    return null;
  }

  @override
  Future<bool?> initialize(
    InitializationSettings initializationSettings, {
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async {
    initializeCalls++;
    settings = initializationSettings;
    onResponse = onDidReceiveNotificationResponse;
    return initializeResult;
  }

  @override
  Future<NotificationAppLaunchDetails?>
  getNotificationAppLaunchDetails() async => launch;

  @override
  Future<List<PendingNotificationRequest>> pendingNotificationRequests() async {
    pendingCalls++;
    return List.of(pending);
  }

  @override
  Future<void> cancel(int id, {String? tag}) async {
    cancelled.add(id);
  }

  @override
  Future<void> zonedSchedule(
    int id,
    String? title,
    String? body,
    tz.TZDateTime scheduledDate,
    NotificationDetails notificationDetails, {
    required AndroidScheduleMode androidScheduleMode,
    String? payload,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    scheduled.add(
      _Scheduled(
        id,
        scheduledDate,
        notificationDetails,
        androidScheduleMode,
        payload,
      ),
    );
  }
}

class _Android extends Fake implements AndroidFlutterLocalNotificationsPlugin {
  bool enabled = true;
  int requestCalls = 0;

  @override
  Future<bool?> areNotificationsEnabled() async => enabled;

  @override
  Future<bool?> requestNotificationsPermission() async {
    requestCalls++;
    return enabled;
  }
}

const _disabledPermissions = NotificationsEnabledOptions(
  isEnabled: false,
  isSoundEnabled: false,
  isAlertEnabled: false,
  isBadgeEnabled: false,
  isProvisionalEnabled: false,
  isCriticalEnabled: false,
  isProvidesAppNotificationSettingsEnabled: false,
);

const _enabledPermissions = NotificationsEnabledOptions(
  isEnabled: true,
  isSoundEnabled: true,
  isAlertEnabled: true,
  isBadgeEnabled: true,
  isProvisionalEnabled: false,
  isCriticalEnabled: false,
  isProvidesAppNotificationSettingsEnabled: false,
);

class _IOS extends Fake implements IOSFlutterLocalNotificationsPlugin {
  bool enabled = false;
  int requestCalls = 0;

  @override
  Future<NotificationsEnabledOptions?> checkPermissions() async =>
      enabled ? _enabledPermissions : _disabledPermissions;

  @override
  Future<bool?> requestPermissions({
    bool sound = false,
    bool alert = false,
    bool badge = false,
    bool provisional = false,
    bool critical = false,
    bool providesAppNotificationSettings = false,
  }) async {
    expect((alert, badge, sound), (true, true, true));
    requestCalls++;
    return true;
  }
}

class _Mac extends Fake implements MacOSFlutterLocalNotificationsPlugin {
  bool enabled = false;
  int requestCalls = 0;

  @override
  Future<NotificationsEnabledOptions?> checkPermissions() async =>
      enabled ? _enabledPermissions : _disabledPermissions;

  @override
  Future<bool?> requestPermissions({
    bool sound = false,
    bool alert = false,
    bool badge = false,
    bool provisional = false,
    bool critical = false,
    bool providesAppNotificationSettings = false,
  }) async {
    expect((alert, badge, sound), (true, true, true));
    requestCalls++;
    return true;
  }
}

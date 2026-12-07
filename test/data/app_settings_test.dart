import 'dart:async';
import 'dart:convert';

import 'package:cat_app/features/settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repository implements AppSettingsRepository {
  AppSettings saved = const AppSettings();
  Completer<AppSettings>? loadGate;
  Completer<void>? saveGate;
  int loadFailures = 0;
  int saveFailures = 0;
  int activeWrites = 0;
  int maxActiveWrites = 0;
  final writes = <AppSettings>[];

  @override
  Future<AppSettings> load() async {
    if (loadFailures > 0) {
      loadFailures--;
      throw StateError('load failed');
    }
    return loadGate == null ? saved : await loadGate!.future;
  }

  @override
  Future<void> save(AppSettings settings) async {
    writes.add(settings);
    activeWrites++;
    if (activeWrites > maxActiveWrites) maxActiveWrites = activeWrites;
    try {
      await saveGate?.future;
      if (saveFailures > 0) {
        saveFailures--;
        throw StateError('save failed');
      }
      saved = settings;
    } finally {
      activeWrites--;
    }
  }
}

void main() {
  ProviderContainer containerFor(_Repository repository) {
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [appSettingsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('默认设置保留系统主题、系统通知与09:00提醒行为', () {
    const settings = AppSettings();
    expect(settings.themeMode, ThemeMode.system);
    expect(settings.reduceMotion, isFalse);
    expect(settings.systemNotificationsEnabled, isTrue);
    expect(settings.notificationTime, const TimeOfDay(hour: 9, minute: 0));
  });

  test('一份JSON持久化完整设置，重新创建仓库后可读取', () async {
    String? stored;
    final repository = SharedPreferencesAppSettingsRepository(
      read: () async => stored,
      write: (value) async {
        stored = value;
      },
    );
    const settings = AppSettings(
      themeMode: ThemeMode.dark,
      reduceMotion: true,
      systemNotificationsEnabled: false,
      notificationHour: 23,
      notificationMinute: 59,
    );
    await repository.save(settings);
    expect(jsonDecode(stored!)['version'], 1);
    final reloaded = SharedPreferencesAppSettingsRepository(
      read: () async => stored,
      write: (_) async {},
    );
    expect(await reloaded.load(), settings);
  });

  test('缺失、损坏或未来版本回退默认，字段类型与时间范围单独容错', () async {
    for (final value in <String?>[null, 'broken', '[]', '{"version": 2}']) {
      final repository = SharedPreferencesAppSettingsRepository(
        read: () async => value,
        write: (_) async {},
      );
      expect(await repository.load(), const AppSettings());
    }
    final partial = AppSettings.fromJson({
      'themeMode': 'futureMode',
      'reduceMotion': true,
      'systemNotificationsEnabled': 'false',
      'notificationHour': 24,
      'notificationMinute': -1,
    });
    expect(partial, const AppSettings(reduceMotion: true));
    expect(
      AppSettings.fromJson({'themeMode': 'light'}).themeMode,
      ThemeMode.light,
    );
  });

  test('底层读取和写入失败向上报告，非法时间不会写入', () async {
    var writes = 0;
    final repository = SharedPreferencesAppSettingsRepository(
      read: () async => throw StateError('platform unavailable'),
      write: (_) async {
        writes++;
        throw StateError('disk full');
      },
    );
    await expectLater(repository.load(), throwsStateError);
    await expectLater(repository.save(const AppSettings()), throwsStateError);
    await expectLater(
      repository.save(const AppSettings(notificationHour: 24)),
      throwsArgumentError,
    );
    expect(writes, 1);
  });

  test('快速变更多字段按顺序保存，后一次保留前次成功内容', () async {
    final gate = Completer<void>();
    final repository = _Repository()..saveGate = gate;
    final container = containerFor(repository);
    await container.read(appSettingsProvider.future);
    final controller = container.read(appSettingsProvider.notifier);
    final operations = [
      controller.setThemeMode(ThemeMode.light),
      controller.setThemeMode(ThemeMode.dark),
      controller.setReduceMotion(true),
      controller.setNotificationTime(const TimeOfDay(hour: 18, minute: 30)),
    ];
    await Future<void>.delayed(Duration.zero);
    expect(repository.writes, hasLength(1));
    expect(container.read(appSettingsWriteStateProvider).busy, isTrue);
    expect(
      container.read(appSettingsProvider).requireValue,
      const AppSettings(),
    );
    gate.complete();
    await Future.wait(operations);
    expect(repository.maxActiveWrites, 1);
    expect(repository.writes, hasLength(4));
    expect(
      repository.saved,
      const AppSettings(
        themeMode: ThemeMode.dark,
        reduceMotion: true,
        notificationHour: 18,
        notificationMinute: 30,
      ),
    );
    expect(container.read(appSettingsProvider).requireValue, repository.saved);
    expect(container.read(appSettingsWriteStateProvider).busy, isFalse);
  });

  test('读取未完成时的更改等待初始快照，不会被迟到读取覆盖', () async {
    final gate = Completer<AppSettings>();
    final repository = _Repository()..loadGate = gate;
    final container = containerFor(repository);
    final controller = container.read(appSettingsProvider.notifier);
    final changed = controller.setReduceMotion(true);
    await Future<void>.delayed(Duration.zero);
    expect(repository.writes, isEmpty);
    gate.complete(const AppSettings(themeMode: ThemeMode.dark));
    await changed;
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(appSettingsProvider).requireValue,
      const AppSettings(themeMode: ThemeMode.dark, reduceMotion: true),
    );
    expect(repository.saved.themeMode, ThemeMode.dark);
  });

  test('写入失败维持确认设置并可重试，后续队列仍能继续', () async {
    final repository = _Repository()..saveFailures = 1;
    final container = containerFor(repository);
    await container.read(appSettingsProvider.future);
    final controller = container.read(appSettingsProvider.notifier);
    await controller.setSystemNotificationsEnabled(false);
    expect(
      container
          .read(appSettingsProvider)
          .requireValue
          .systemNotificationsEnabled,
      isTrue,
    );
    expect(
      container.read(appSettingsWriteStateProvider).error,
      contains('保存失败'),
    );
    expect(container.read(appSettingsWriteStateProvider).busy, isFalse);
    await controller.retryLastWrite();
    expect(
      container
          .read(appSettingsProvider)
          .requireValue
          .systemNotificationsEnabled,
      isFalse,
    );
    expect(container.read(appSettingsWriteStateProvider).error, isNull);
    await controller.setThemeMode(ThemeMode.dark);
    expect(repository.saved.themeMode, ThemeMode.dark);
    expect(repository.saved.systemNotificationsEnabled, isFalse);
  });

  test('读取失败可显式重新读取，同值设置无需再次写磁盘', () async {
    final repository = _Repository()..loadFailures = 1;
    final container = containerFor(repository);
    await expectLater(
      container.read(appSettingsProvider.future),
      throwsStateError,
    );
    expect(container.read(appSettingsProvider).hasError, isTrue);
    container.invalidate(appSettingsProvider);
    expect(
      await container.read(appSettingsProvider.future),
      const AppSettings(),
    );
    await container
        .read(appSettingsProvider.notifier)
        .setThemeMode(ThemeMode.system);
    expect(repository.writes, isEmpty);
  });

  test('本地主页自定义背景路径与柔光遮罩正确持久化、校验与恢复默认', () async {
    String? stored;
    final repository = SharedPreferencesAppSettingsRepository(
      read: () async => stored,
      write: (value) async {
        stored = value;
      },
    );
    const settings = AppSettings(
      homeBackgroundPath: 'photos/custom-bg.jpg',
      homeBackgroundDim: 0.45,
    );
    await repository.save(settings);
    expect(await repository.load(), settings);

    // 非法路径会被安全忽略，超范围遮罩会被夹逼到合法区间
    final sanitized = AppSettings.fromJson(<String, dynamic>{
      'version': 1,
      'homeBackgroundPath': '../evil.jpg',
      'homeBackgroundDim': 1.5,
    });
    expect(sanitized.homeBackgroundPath, isNull);
    expect(sanitized.homeBackgroundDim, AppSettings.maxHomeBackgroundDim);

    final memRepo = _Repository();
    final container = containerFor(memRepo);
    await container.read(appSettingsProvider.future);
    final controller = container.read(appSettingsProvider.notifier);
    await controller.setHomeBackgroundPath('photos/bg-1.jpg');
    await controller.setHomeBackgroundDim(0.5);
    expect(memRepo.saved.homeBackgroundPath, 'photos/bg-1.jpg');
    expect(memRepo.saved.homeBackgroundDim, 0.5);
    await controller.clearHomeBackground();
    expect(memRepo.saved.homeBackgroundPath, isNull);
  });
}

import 'dart:async';
import 'dart:typed_data';

import 'package:cat_app/core/theme/app_theme.dart';
import 'package:cat_app/data/photo/photo_store.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/features/settings/app_settings.dart';
import 'package:cat_app/features/settings/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;

import '../data/photo_store_test.dart' show MemoryPhotoStore;

class _Repository implements AppSettingsRepository {
  AppSettings saved = const AppSettings();
  Completer<AppSettings>? loading;
  Completer<void>? saving;
  int readFailures = 0;
  int saveFailures = 0;
  final writes = <AppSettings>[];

  @override
  Future<AppSettings> load() async {
    if (readFailures > 0) {
      readFailures--;
      throw StateError('read failed');
    }
    return loading == null ? saved : await loading!.future;
  }

  @override
  Future<void> save(AppSettings value) async {
    writes.add(value);
    await saving?.future;
    if (saveFailures > 0) {
      saveFailures--;
      throw StateError('save failed');
    }
    saved = value;
  }
}

void main() {
  Future<void> flush(WidgetTester tester) async {
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<ProviderContainer> mount(
    WidgetTester tester, {
    _Repository? repository,
    WidgetBuilder? backupSectionBuilder,
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        appSettingsRepositoryProvider.overrideWithValue(
          repository ?? _Repository(),
        ),
      ],
    );
    final router = GoRouter(
      initialLocation: '/settings',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('首页目的地')),
        ),
        GoRoute(
          path: '/settings',
          builder: (_, _) =>
              SettingsPage(backupSectionBuilder: backupSectionBuilder),
        ),
        GoRoute(
          path: '/reminders',
          builder: (_, _) => const Scaffold(body: Text('提醒管理目的地')),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: buildAppTheme(brightness: brightness, accent: Colors.orange),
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

  Finder toggle(String key) => find.byKey(ValueKey(key));

  testWidgets('加载持久设置并呈现主题、动效、通知和本地存储说明', (tester) async {
    final repository = _Repository()
      ..saved = const AppSettings(
        themeMode: ThemeMode.dark,
        reduceMotion: true,
        notificationHour: 18,
        notificationMinute: 30,
      );
    await mount(tester, repository: repository);
    expect(find.text('深色'), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(toggle('settings-reduce-motion')).value,
      isTrue,
    );
    expect(
      tester
          .widget<SwitchListTile>(toggle('settings-system-notifications'))
          .value,
      isTrue,
    );
    expect(find.text('18:30'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('关于猫咪档案'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('不会自动同步到其他设备'), findsOneWidget);
    expect(find.textContaining('清理站点数据'), findsOneWidget);
    expect(repository.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('外观选择与减弱动画写入已确认设置', (tester) async {
    final repository = _Repository();
    final container = await mount(tester, repository: repository);
    await tester.tap(find.byType(DropdownButton<ThemeMode>));
    await flush(tester);
    await tester.tap(find.text('深色').last);
    await flush(tester);
    expect(
      container.read(appSettingsProvider).requireValue.themeMode,
      ThemeMode.dark,
    );
    await tester.tap(toggle('settings-reduce-motion'));
    await flush(tester);
    expect(repository.saved.reduceMotion, isTrue);
    expect(repository.saved.themeMode, ThemeMode.dark);
    expect(tester.takeException(), isNull);
  });

  testWidgets('通知关闭后禁用时间选择，重新开启保留原时间', (tester) async {
    final repository = _Repository()
      ..saved = const AppSettings(notificationHour: 7, notificationMinute: 45);
    await mount(tester, repository: repository);
    final notifications = toggle('settings-system-notifications');
    await tester.scrollUntilVisible(
      notifications,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(notifications);
    await flush(tester);
    await tester.tap(notifications);
    await flush(tester);
    expect(repository.saved.systemNotificationsEnabled, isFalse);
    final time = find.byKey(const ValueKey('settings-notification-time'));
    expect(tester.widget<OutlinedButton>(time).onPressed, isNull);
    expect(find.text('07:45'), findsOneWidget);
    await tester.tap(toggle('settings-system-notifications'));
    await flush(tester);
    expect(repository.saved.systemNotificationsEnabled, isTrue);
    expect(repository.saved.notificationHour, 7);
    expect(repository.saved.notificationMinute, 45);
    expect(tester.widget<OutlinedButton>(time).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('选择通知时间保存小时与分钟，取消不保存', (tester) async {
    final repository = _Repository();
    await mount(tester, repository: repository);
    final time = find.byKey(const ValueKey('settings-notification-time'));
    await tester.scrollUntilVisible(
      time,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(time);
    await flush(tester);
    await tester.tap(time);
    await flush(tester);
    final fields = find.descendant(
      of: find.byType(TimePickerDialog),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(fields.at(0), '18');
    await tester.enterText(fields.at(1), '30');
    await tester.tap(find.text('确定'));
    await flush(tester);
    expect(repository.saved.notificationHour, 18);
    expect(repository.saved.notificationMinute, 30);
    expect(find.text('18:30'), findsOneWidget);
    await tester.tap(time);
    await flush(tester);
    await tester.tap(find.text('取消'));
    await flush(tester);
    expect(repository.writes, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('读取期间控件禁用，失败可显式重新读取', (tester) async {
    final loading = Completer<AppSettings>();
    final repository = _Repository()..loading = loading;
    await mount(tester, repository: repository);
    expect(find.text('正在读取设置…'), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(toggle('settings-reduce-motion')).onChanged,
      isNull,
    );
    loading.completeError(StateError('platform unavailable'));
    await flush(tester);
    expect(find.text('设置暂时读取失败，请重试'), findsOneWidget);
    repository.loading = null;
    repository.saved = const AppSettings(themeMode: ThemeMode.light);
    await tester.tap(find.text('重新读取'));
    await flush(tester);
    expect(find.text('浅色'), findsOneWidget);
    expect(find.text('设置暂时读取失败，请重试'), findsNothing);
    expect(
      tester.widget<SwitchListTile>(toggle('settings-reduce-motion')).onChanged,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('保存期间锁定控件，失败保持旧值并允许重试', (tester) async {
    final saving = Completer<void>();
    final repository = _Repository()
      ..saving = saving
      ..saveFailures = 1;
    await mount(tester, repository: repository);
    await tester.tap(toggle('settings-reduce-motion'));
    await flush(tester);
    expect(find.text('正在保存设置…'), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(toggle('settings-reduce-motion')).value,
      isFalse,
    );
    expect(
      tester.widget<SwitchListTile>(toggle('settings-reduce-motion')).onChanged,
      isNull,
    );
    saving.complete();
    await flush(tester);
    expect(find.text('保存失败，仍在使用之前的设置'), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(toggle('settings-reduce-motion')).value,
      isFalse,
    );
    repository.saving = null;
    await tester.tap(find.text('重试保存'));
    await flush(tester);
    expect(repository.saved.reduceMotion, isTrue);
    expect(find.text('保存失败，仍在使用之前的设置'), findsNothing);
    expect(repository.writes, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('管理提醒路由可操作，数据备份区域可由集成方提供', (tester) async {
    await mount(tester, backupSectionBuilder: (_) => const Text('完整备份组件'));
    await tester.scrollUntilVisible(
      find.text('完整备份组件'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('完整备份组件'), findsOneWidget);
    final manage = find.byKey(const ValueKey('settings-manage-reminders'));
    await tester.scrollUntilVisible(
      manage,
      -250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(manage);
    await flush(tester);
    await tester.tap(manage);
    await flush(tester);
    expect(find.text('提醒管理目的地'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('主题写入失败后下拉框恢复已确认选项', (tester) async {
    final repository = _Repository()..saveFailures = 2;
    await mount(tester, repository: repository);
    await tester.tap(find.byType(DropdownButton<ThemeMode>));
    await flush(tester);
    await tester.tap(find.text('深色').last);
    await flush(tester);
    expect(find.text('保存失败，仍在使用之前的设置'), findsOneWidget);
    expect(find.text('跟随系统'), findsOneWidget);
    expect(find.text('深色'), findsNothing);
    expect(repository.saved.themeMode, ThemeMode.system);
    await tester.tap(find.byType(DropdownButton<ThemeMode>));
    await flush(tester);
    await tester.tap(find.text('浅色').last);
    await flush(tester);
    expect(find.text('跟随系统'), findsOneWidget);
    expect(find.text('浅色'), findsNothing);
    expect(repository.saved.themeMode, ThemeMode.system);
    await tester.tap(find.text('重试保存'));
    await flush(tester);
    expect(find.text('浅色'), findsOneWidget);
    expect(repository.saved.themeMode, ThemeMode.light);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320宽两倍字体的深色设置页可滚动和切换', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _Repository();
    await mount(
      tester,
      repository: repository,
      textScale: 2,
      brightness: Brightness.dark,
    );
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(toggle('settings-reduce-motion'));
    await tester.tap(toggle('settings-reduce-motion'));
    await flush(tester);
    expect(repository.saved.reduceMotion, isTrue);
    await tester.scrollUntilVisible(
      find.text('关于猫咪档案'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('直接打开设置页时返回按钮仍能到首页', (tester) async {
    await mount(tester);
    await tester.tap(find.byTooltip('返回'));
    await flush(tester);
    expect(find.text('首页目的地'), findsOneWidget);
  });

  testWidgets('设置页可选择自定义主页背景并恢复默认，仅保存在本机', (tester) async {
    final _Repository repository = _Repository();
    final _BgPickerPhotoStore photos = _BgPickerPhotoStore();
    final img.Image sample = img.Image(width: 16, height: 16);
    img.fill(sample, color: img.ColorRgb8(230, 200, 175));
    photos.selected = PendingPhoto(
      sourceName: 'home_bg.jpg',
      bytes: Uint8List.fromList(img.encodeJpg(sample)),
    );

    final ProviderContainer container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        appSettingsRepositoryProvider.overrideWithValue(repository),
        photoStoreProvider.overrideWithValue(photos),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(
            brightness: Brightness.light,
            accent: Colors.orange,
          ),
          home: const SettingsPage(),
        ),
      ),
    );
    await flush(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      container.dispose();
    });

    await tester.scrollUntilVisible(
      toggle('settings-pick-home-bg'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await flush(tester);
    expect(find.text('仅保存在本机，不会同步到其他设备'), findsOneWidget);
    await tester.tap(toggle('settings-pick-home-bg'));
    await flush(tester);

    expect(repository.saved.homeBackgroundPath, isNotNull);
    final String savedPath = repository.saved.homeBackgroundPath!;
    expect(await photos.readBytes(savedPath), isNotNull);
    expect(toggle('settings-clear-home-bg'), findsOneWidget);
    expect(toggle('settings-home-bg-dim'), findsOneWidget);

    await tester.scrollUntilVisible(
      toggle('settings-clear-home-bg'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await flush(tester);
    await tester.tap(toggle('settings-clear-home-bg'));
    await flush(tester);

    expect(repository.saved.homeBackgroundPath, isNull);
    expect(await photos.readBytes(savedPath), isNull);
    expect(tester.takeException(), isNull);
  });
}

class _BgPickerPhotoStore extends MemoryPhotoStore {
  PendingPhoto? selected;

  @override
  Future<List<PendingPhoto>> pickGallery({required int maxCount}) async =>
      selected == null ? const <PendingPhoto>[] : <PendingPhoto>[selected!];
}

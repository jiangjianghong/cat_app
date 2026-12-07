import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../core/theme/colors.dart';
import '../core/utils/haptics.dart';
import '../core/widgets/startup_reveal.dart';
import '../data/cloud/cloud_providers.dart';
import '../data/providers.dart';
import '../features/cat/cat_profile_providers.dart';
import '../features/reminders/reminder_providers.dart';
import '../features/settings/app_settings.dart';
import 'app_router.dart';

class CatApp extends ConsumerStatefulWidget {
  const CatApp({super.key});

  @override
  ConsumerState<CatApp> createState() => _CatAppState();
}

class _CatAppState extends ConsumerState<CatApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(localDayProvider);
      ref.invalidate(historyNowProvider);
      ref.invalidate(reminderClockProvider);
      ref.read(notificationControllerProvider.notifier).refresh();
      if (ref.read(authUserProvider).value != null) {
        unawaited(ref.read(syncEngineProvider).onAppResumed());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings =
        ref.watch(appSettingsProvider).value ?? const AppSettings();
    if (ref.watch(authUserProvider).value != null) {
      ref.watch(syncEngineProvider);
    }
    if (ref.read(hapticsEnabledProvider) != settings.hapticsEnabled) {
      final bool nextHaptics = settings.hapticsEnabled;
      scheduleMicrotask(() {
        if (mounted) {
          ref.read(hapticsEnabledProvider.notifier).setEnabled(nextHaptics);
        }
      });
    }
    ref.watch(notificationControllerProvider);
    ref.listen(notificationRouteProvider, (_, route) {
      if (route != null) ref.read(routerProvider).go(route);
    });
    return MaterialApp.router(
      title: '猫咪档案',
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const <Locale>[Locale('zh', 'CN')],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      themeMode: settings.themeMode,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations:
              MediaQuery.disableAnimationsOf(context) || settings.reduceMotion,
        ),
        child: StartupReveal(child: child!),
      ),
      // 首页会按当前猫的主题色再包一层 Theme，这里只提供兜底
      theme: buildAppTheme(
        brightness: Brightness.light,
        accent: catThemePalette[0],
      ),
      darkTheme: buildAppTheme(
        brightness: Brightness.dark,
        accent: catThemePaletteDark[0],
      ),
      routerConfig: ref.watch(routerProvider),
    );
  }
}

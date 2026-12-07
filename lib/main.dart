import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'data/cloud/supabase_config.dart';
import 'data/providers.dart';
import 'features/settings/app_settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeSupabaseSafely();
  final ProviderContainer container = ProviderContainer();
  runApp(
    UncontrolledProviderScope(container: container, child: const CatApp()),
  );
  unawaited(_cleanPhotoOrphans(container));
}

Future<void> _cleanPhotoOrphans(ProviderContainer container) async {
  try {
    final Set<String> extra = <String>{};
    try {
      final AppSettings settings = await container.read(
        appSettingsProvider.future,
      );
      final String? bgPath = settings.homeBackgroundPath?.trim();
      if (bgPath != null && bgPath.isNotEmpty) {
        extra.add(bgPath);
      }
    } catch (_) {
      // 设置读取失败时保守跳过本次孤儿扫描，避免误删主页自定义背景。
      return;
    }
    await container
        .read(catProfileServiceProvider)
        .cleanOrphans(extraReferencedPaths: extra);
  } catch (_) {
    // 清理是后台维护任务，失败不应阻塞首页启动。
  }
}

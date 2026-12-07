import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'data/cloud/supabase_config.dart';
import 'data/providers.dart';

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
    await container.read(catProfileServiceProvider).cleanOrphans();
  } catch (_) {
    // 清理是后台维护任务，失败不应阻塞首页启动。
  }
}

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Supabase 客户端连接配置。
///
/// 仅包含可公开的 Project URL 与 Publishable Key，绝不包含 secret / service_role key。
/// 后续迁移到新项目时，可直接通过 `--dart-define` 覆盖或更新此处默认值：
/// `flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_PUBLISHABLE_KEY=...`
class SupabaseConfig {
  const SupabaseConfig._();

  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://iufhcxrmranaexozlvmo.supabase.co',
  );

  static const String publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_Zgs9QvZPXUfUSuSjnIUIVg_e0PHVOlN',
  );

  static bool get isConfigured =>
      url.trim().isNotEmpty && publishableKey.trim().isNotEmpty;
}

bool _supabaseReady = false;

bool get isSupabaseReady => _supabaseReady;

/// 在应用启动时安全初始化 Supabase；即使离线或测试环境未初始化也不阻塞本地使用。
Future<bool> initializeSupabaseSafely() async {
  if (_supabaseReady) return true;
  if (!SupabaseConfig.isConfigured) return false;
  try {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.publishableKey,
      // 默认配置会在进入后台时断开 Realtime Socket、回到前台时自动重连，节省免费版并发连接额度。
      realtimeLifecycleOptions: const RealtimeLifecycleOptions(),
      debug: false,
    );
    _supabaseReady = true;
    return true;
  } catch (error) {
    if (kDebugMode) {
      debugPrint('Supabase initialization skipped/failed: $error');
    }
    return false;
  }
}

SupabaseClient? tryGetSupabaseClient() {
  if (!_supabaseReady) return null;
  try {
    return Supabase.instance.client;
  } catch (_) {
    return null;
  }
}

import 'package:cat_app/features/settings/app_settings.dart';

class MemoryAppSettingsRepository implements AppSettingsRepository {
  AppSettings value = const AppSettings();
  @override
  Future<AppSettings> load() async => value;
  @override
  Future<void> save(AppSettings settings) async => value = settings;
}

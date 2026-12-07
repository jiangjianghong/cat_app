import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/history_range.dart';
import '../../data/models/record_type.dart';

@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.reduceMotion = false,
    this.systemNotificationsEnabled = true,
    this.notificationHour = 9,
    this.notificationMinute = 0,
    this.hapticsEnabled = true,
    this.defaultHistoryRange = HistoryRange.days90,
    this.defaultIntervals = const <String, int>{},
    this.favoriteFoodBrands = const <String>[],
    this.homeBackgroundPath,
    this.homeBackgroundDim = defaultHomeBackgroundDim,
  });

  static const double defaultHomeBackgroundDim = 0.32;
  static const double minHomeBackgroundDim = 0.0;
  static const double maxHomeBackgroundDim = 0.80;

  final ThemeMode themeMode;
  final bool reduceMotion;
  final bool systemNotificationsEnabled;
  final int notificationHour;
  final int notificationMinute;
  final bool hapticsEnabled;
  final HistoryRange defaultHistoryRange;

  /// 新建猫咪时覆盖各类排期提醒默认周期的模板（key 为 [RecordType.storageKey]）。
  final Map<String, int> defaultIntervals;

  /// 用户保存的常用猫粮品牌（去重保序，最多 50 个）。
  final List<String> favoriteFoodBrands;

  /// 仅保存在本机的主页自定义背景图逻辑路径（`photos/<uuid>.jpg`），不随云同步。
  final String? homeBackgroundPath;

  /// 自定义主页背景上的柔光遮罩不透明度（0.0 ~ 0.80），保证前景文字与磁贴清晰可读。
  final double homeBackgroundDim;

  TimeOfDay get notificationTime =>
      TimeOfDay(hour: notificationHour, minute: notificationMinute);

  /// 某记录类型新建猫时采用的默认周期（若用户未自定义则回退到内置推荐值）。
  int defaultIntervalFor(RecordType type) {
    final int? custom = defaultIntervals[type.storageKey];
    if (custom != null && custom >= 1 && custom <= 3650) return custom;
    return type.recommendedIntervalDays;
  }

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? reduceMotion,
    bool? systemNotificationsEnabled,
    int? notificationHour,
    int? notificationMinute,
    bool? hapticsEnabled,
    HistoryRange? defaultHistoryRange,
    Map<String, int>? defaultIntervals,
    List<String>? favoriteFoodBrands,
    String? homeBackgroundPath,
    bool clearHomeBackground = false,
    double? homeBackgroundDim,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    systemNotificationsEnabled:
        systemNotificationsEnabled ?? this.systemNotificationsEnabled,
    notificationHour: notificationHour ?? this.notificationHour,
    notificationMinute: notificationMinute ?? this.notificationMinute,
    hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
    defaultHistoryRange: defaultHistoryRange ?? this.defaultHistoryRange,
    defaultIntervals: defaultIntervals == null
        ? this.defaultIntervals
        : Map<String, int>.unmodifiable(defaultIntervals),
    favoriteFoodBrands: favoriteFoodBrands == null
        ? this.favoriteFoodBrands
        : normalizeFoodBrands(favoriteFoodBrands),
    homeBackgroundPath: clearHomeBackground
        ? null
        : (homeBackgroundPath ?? this.homeBackgroundPath),
    homeBackgroundDim: normalizeHomeBackgroundDim(
      homeBackgroundDim ?? this.homeBackgroundDim,
    ),
  );

  static String? normalizeHomeBackgroundPath(Object? raw) {
    if (raw is! String) return null;
    final String trimmed = raw.trim();
    if (!trimmed.startsWith('photos/') || trimmed.length > 256) return null;
    final String name = trimmed.substring('photos/'.length);
    if (name.isEmpty ||
        name != name.trim() ||
        name.endsWith('.') ||
        RegExp(r'[/\\\x00-\x1f<>:"|?*]').hasMatch(name)) {
      return null;
    }
    return trimmed;
  }

  static double normalizeHomeBackgroundDim(num value) {
    final double v = value.toDouble();
    if (!v.isFinite) return defaultHomeBackgroundDim;
    return v.clamp(minHomeBackgroundDim, maxHomeBackgroundDim).toDouble();
  }

  static List<String> normalizeFoodBrands(Iterable<Object?> raw) {
    final List<String> result = <String>[];
    final Set<String> seen = <String>{};
    for (final Object? item in raw) {
      if (item is! String) continue;
      final String trimmed = item.trim();
      if (trimmed.isEmpty || trimmed.length > 64) continue;
      if (seen.add(trimmed)) {
        result.add(trimmed);
        if (result.length >= 50) break;
      }
    }
    return result.isEmpty
        ? const <String>[]
        : List<String>.unmodifiable(result);
  }

  Map<String, Object> toJson() => <String, Object>{
    'version': 1,
    'themeMode': themeMode.name,
    'reduceMotion': reduceMotion,
    'systemNotificationsEnabled': systemNotificationsEnabled,
    'notificationHour': notificationHour,
    'notificationMinute': notificationMinute,
    'hapticsEnabled': hapticsEnabled,
    'defaultHistoryRange': defaultHistoryRange.name,
    if (defaultIntervals.isNotEmpty) 'defaultIntervals': defaultIntervals,
    if (favoriteFoodBrands.isNotEmpty) 'favoriteFoodBrands': favoriteFoodBrands,
    'homeBackgroundPath': ?homeBackgroundPath,
    if (homeBackgroundPath != null ||
        homeBackgroundDim != defaultHomeBackgroundDim)
      'homeBackgroundDim': homeBackgroundDim,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    if (json['version'] != null && json['version'] != 1) {
      return const AppSettings();
    }
    ThemeMode? mode;
    for (final ThemeMode candidate in ThemeMode.values) {
      if (candidate.name == json['themeMode']) {
        mode = candidate;
        break;
      }
    }
    HistoryRange? range;
    for (final HistoryRange candidate in HistoryRange.values) {
      if (candidate.name == json['defaultHistoryRange']) {
        range = candidate;
        break;
      }
    }
    final Map<String, int> intervals = <String, int>{};
    final Object? rawIntervals = json['defaultIntervals'];
    if (rawIntervals is Map<String, dynamic>) {
      for (final MapEntry<String, dynamic> entry in rawIntervals.entries) {
        final RecordType? type = RecordType.fromStorageKey(entry.key);
        final Object? days = entry.value;
        if (type != null &&
            type.display == TileDisplayKind.schedule &&
            days is int &&
            days >= 1 &&
            days <= 3650) {
          intervals[type.storageKey] = days;
        }
      }
    }
    final Object? rawBrands = json['favoriteFoodBrands'];
    final List<String> brands = rawBrands is List<Object?>
        ? normalizeFoodBrands(rawBrands)
        : const <String>[];
    final Object? hour = json['notificationHour'];
    final Object? minute = json['notificationMinute'];
    final String? bgPath = normalizeHomeBackgroundPath(
      json['homeBackgroundPath'],
    );
    final Object? rawBgDim = json['homeBackgroundDim'];
    final double bgDim = rawBgDim is num
        ? normalizeHomeBackgroundDim(rawBgDim)
        : defaultHomeBackgroundDim;
    return AppSettings(
      themeMode: mode ?? ThemeMode.system,
      reduceMotion: json['reduceMotion'] is bool
          ? json['reduceMotion'] as bool
          : false,
      systemNotificationsEnabled: json['systemNotificationsEnabled'] is bool
          ? json['systemNotificationsEnabled'] as bool
          : true,
      notificationHour: hour is int && hour >= 0 && hour <= 23 ? hour : 9,
      notificationMinute: minute is int && minute >= 0 && minute <= 59
          ? minute
          : 0,
      hapticsEnabled: json['hapticsEnabled'] is bool
          ? json['hapticsEnabled'] as bool
          : true,
      defaultHistoryRange: range ?? HistoryRange.days90,
      defaultIntervals: intervals.isEmpty
          ? const <String, int>{}
          : Map<String, int>.unmodifiable(intervals),
      favoriteFoodBrands: brands,
      homeBackgroundPath: bgPath,
      homeBackgroundDim: bgDim,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      themeMode == other.themeMode &&
      reduceMotion == other.reduceMotion &&
      systemNotificationsEnabled == other.systemNotificationsEnabled &&
      notificationHour == other.notificationHour &&
      notificationMinute == other.notificationMinute &&
      hapticsEnabled == other.hapticsEnabled &&
      defaultHistoryRange == other.defaultHistoryRange &&
      mapEquals(defaultIntervals, other.defaultIntervals) &&
      listEquals(favoriteFoodBrands, other.favoriteFoodBrands) &&
      homeBackgroundPath == other.homeBackgroundPath &&
      homeBackgroundDim == other.homeBackgroundDim;

  @override
  int get hashCode {
    final List<String> keys = defaultIntervals.keys.toList()..sort();
    return Object.hash(
      themeMode,
      reduceMotion,
      systemNotificationsEnabled,
      notificationHour,
      notificationMinute,
      hapticsEnabled,
      defaultHistoryRange,
      Object.hashAll(<Object>[
        for (final String key in keys) Object.hash(key, defaultIntervals[key]),
      ]),
      Object.hashAll(favoriteFoodBrands),
      homeBackgroundPath,
      homeBackgroundDim,
    );
  }
}

abstract interface class AppSettingsRepository {
  Future<AppSettings> load();
  Future<void> save(AppSettings settings);
}

/// A single value keeps the hour/minute and the rest of a settings snapshot together.
class SharedPreferencesAppSettingsRepository implements AppSettingsRepository {
  SharedPreferencesAppSettingsRepository({
    SharedPreferencesAsync? preferences,
    Future<String?> Function()? read,
    Future<void> Function(String value)? write,
  }) : _read =
           read ??
           (() async =>
               (preferences ?? SharedPreferencesAsync()).getString(storageKey)),
       _write =
           write ??
           ((value) async {
             await (preferences ?? SharedPreferencesAsync()).setString(
               storageKey,
               value,
             );
           });

  static const storageKey = 'cat_app.settings.v1';
  final Future<String?> Function() _read;
  final Future<void> Function(String value) _write;

  @override
  Future<AppSettings> load() async {
    final value = await _read();
    if (value == null) return const AppSettings();
    try {
      final decoded = jsonDecode(value);
      return decoded is Map<String, dynamic>
          ? AppSettings.fromJson(decoded)
          : const AppSettings();
    } on FormatException {
      return const AppSettings();
    }
  }

  @override
  Future<void> save(AppSettings settings) async {
    if (settings.notificationHour < 0 ||
        settings.notificationHour > 23 ||
        settings.notificationMinute < 0 ||
        settings.notificationMinute > 59) {
      throw ArgumentError('通知时间无效');
    }
    for (final MapEntry<String, int> entry
        in settings.defaultIntervals.entries) {
      final RecordType? type = RecordType.fromStorageKey(entry.key);
      if (type == null ||
          type.display != TileDisplayKind.schedule ||
          entry.value < 1 ||
          entry.value > 3650) {
        throw ArgumentError('默认周期天数无效');
      }
    }
    await _write(jsonEncode(settings.toJson()));
  }
}

final appSettingsRepositoryProvider = Provider<AppSettingsRepository>(
  (ref) => SharedPreferencesAppSettingsRepository(),
);

@immutable
class AppSettingsWriteState {
  const AppSettingsWriteState({this.busy = false, this.error});
  final bool busy;
  final String? error;
}

class AppSettingsWriteStatus extends Notifier<AppSettingsWriteState> {
  @override
  AppSettingsWriteState build() => const AppSettingsWriteState();

  void update(AppSettingsWriteState value) => state = value;
}

final appSettingsWriteStateProvider =
    NotifierProvider<AppSettingsWriteStatus, AppSettingsWriteState>(
      AppSettingsWriteStatus.new,
    );

typedef _Mutation = AppSettings Function(AppSettings current);

class AppSettingsController extends AsyncNotifier<AppSettings> {
  late AppSettingsRepository _repository;
  AppSettings? _confirmed;
  Future<void> _writes = Future<void>.value();
  int _pending = 0;
  _Mutation? _retry;
  String? _error;

  @override
  Future<AppSettings> build() async {
    _repository = ref.watch(appSettingsRepositoryProvider);
    _pending = 0;
    _retry = null;
    _error = null;
    final writeStatus = ref.read(appSettingsWriteStateProvider.notifier);
    ref.onDispose(() {
      scheduleMicrotask(() {
        if (writeStatus.ref.mounted) {
          writeStatus.update(const AppSettingsWriteState());
        }
      });
    });
    scheduleMicrotask(() {
      if (ref.mounted && _pending == 0 && _error == null) {
        _publishWriteState();
      }
    });
    final loaded = await _repository.load();
    // All mutations await this load before they write, so an older load cannot
    // later replace a confirmed save.
    _confirmed = loaded;
    return loaded;
  }

  Future<void> setThemeMode(ThemeMode value) =>
      _enqueue((current) => current.copyWith(themeMode: value));

  Future<void> setReduceMotion(bool value) =>
      _enqueue((current) => current.copyWith(reduceMotion: value));

  Future<void> setHapticsEnabled(bool value) =>
      _enqueue((current) => current.copyWith(hapticsEnabled: value));

  Future<void> setDefaultHistoryRange(HistoryRange value) =>
      _enqueue((current) => current.copyWith(defaultHistoryRange: value));

  Future<void> setDefaultInterval(RecordType type, int? days) => _enqueue((
    current,
  ) {
    if (type.display != TileDisplayKind.schedule) return current;
    final Map<String, int> next = <String, int>{...current.defaultIntervals};
    if (days == null || days == type.recommendedIntervalDays) {
      next.remove(type.storageKey);
    } else if (days >= 1 && days <= 3650) {
      next[type.storageKey] = days;
    }
    return current.copyWith(defaultIntervals: next);
  });

  Future<void> resetDefaultIntervals() => _enqueue(
    (current) => current.copyWith(defaultIntervals: const <String, int>{}),
  );

  Future<void> addFavoriteFoodBrand(String brand) => _enqueue((current) {
    final String trimmed = brand.trim();
    if (trimmed.isEmpty ||
        trimmed.length > 64 ||
        current.favoriteFoodBrands.contains(trimmed)) {
      return current;
    }
    return current.copyWith(
      favoriteFoodBrands: <String>[...current.favoriteFoodBrands, trimmed],
    );
  });

  Future<void> removeFavoriteFoodBrand(String brand) => _enqueue((current) {
    final String trimmed = brand.trim();
    if (!current.favoriteFoodBrands.contains(trimmed)) return current;
    return current.copyWith(
      favoriteFoodBrands: current.favoriteFoodBrands
          .where((String item) => item != trimmed)
          .toList(),
    );
  });

  Future<void> setSystemNotificationsEnabled(bool value) => _enqueue(
    (current) => current.copyWith(systemNotificationsEnabled: value),
  );

  Future<void> setNotificationTime(TimeOfDay value) => _enqueue(
    (current) => current.copyWith(
      notificationHour: value.hour,
      notificationMinute: value.minute,
    ),
  );

  Future<void> setHomeBackgroundPath(String? path) => _enqueue((current) {
    if (path == null) {
      return current.copyWith(clearHomeBackground: true);
    }
    final String? normalized = AppSettings.normalizeHomeBackgroundPath(path);
    if (normalized == null) return current;
    return current.copyWith(homeBackgroundPath: normalized);
  });

  Future<void> setHomeBackgroundDim(double dim) => _enqueue(
    (current) => current.copyWith(
      homeBackgroundDim: AppSettings.normalizeHomeBackgroundDim(dim),
    ),
  );

  Future<void> clearHomeBackground() =>
      _enqueue((current) => current.copyWith(clearHomeBackground: true));

  Future<void> retryLastWrite() {
    if (!ref.mounted) return Future<void>.value();
    final mutation = _retry;
    if (mutation == null) {
      if (_error != null) {
        _error = null;
        _publishWriteState();
      }
      return Future<void>.value();
    }
    return _enqueue(mutation);
  }

  Future<void> _enqueue(_Mutation mutation) {
    if (!ref.mounted) return Future<void>.value();
    _pending++;
    _error = null;
    _publishWriteState();
    final done = Completer<void>();
    _writes = _writes.then((_) async {
      try {
        if (!ref.mounted) return;
        final current = _confirmed ?? await future;
        if (!ref.mounted) return;
        final next = mutation(current);
        if (next != current) await _repository.save(next);
        if (!ref.mounted) return;
        _confirmed = next;
        _retry = null;
        _error = null;
        state = AsyncData(next);
      } on Object {
        if (ref.mounted) {
          _retry = mutation;
          _error = '保存失败，仍在使用之前的设置';
        }
      } finally {
        _pending--;
        if (ref.mounted) _publishWriteState();
        done.complete();
      }
    });
    return done.future;
  }

  void _publishWriteState() {
    ref
        .read(appSettingsWriteStateProvider.notifier)
        .update(AppSettingsWriteState(busy: _pending > 0, error: _error));
  }
}

final appSettingsProvider =
    AsyncNotifierProvider<AppSettingsController, AppSettings>(
      AppSettingsController.new,
    );

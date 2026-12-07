import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cloud/cloud_providers.dart';
import 'cloud/sync_engine.dart';
import 'db/database.dart';
import 'db/web_database_options.dart';
import 'models/record_type.dart';
import 'models/tile_state.dart';
import 'repositories/cat_repository.dart';
import 'repositories/record_repository.dart';
import 'repositories/reminder_repository.dart';
import 'repositories/tile_repository.dart';
import 'photo/photo_store.dart';
import 'services/record_submission_service.dart';
import 'services/cat_profile_service.dart';

/// 定位一块磁贴所需的最小信息。
///
/// 用 Dart record 而非自定义类：record 自带结构化相等，
/// Riverpod 的 family 缓存能正确复用，不必手写 == 和 hashCode。
typedef TileKey = ({String catId, RecordType type});

final Provider<AppDatabase> databaseProvider = Provider<AppDatabase>((Ref ref) {
  final AppDatabase db = AppDatabase();
  ref.onDispose(() async {
    try {
      await db.close();
    } catch (_) {
      // A failed lazy connection rethrows its opening error on close.
    }
  });
  return db;
});

final Provider<CatRepository> catRepositoryProvider = Provider<CatRepository>(
  (Ref ref) {
    final SyncEngine sync = ref.watch(syncEngineProvider);
    return CatRepository(
      ref.watch(databaseProvider),
      shouldQueueSync: () => sync.isSignedIn,
      onMutationQueued: sync.schedulePush,
    );
  },
);

final Provider<RecordRepository> recordRepositoryProvider =
    Provider<RecordRepository>((Ref ref) {
      final SyncEngine sync = ref.watch(syncEngineProvider);
      return RecordRepository(
        ref.watch(databaseProvider),
        currentUserId: () => sync.currentUserId,
        shouldQueueSync: () => sync.isSignedIn,
        onMutationQueued: sync.schedulePush,
      );
    });

final Provider<ReminderRepository> reminderRepositoryProvider =
    Provider<ReminderRepository>((Ref ref) {
      final SyncEngine sync = ref.watch(syncEngineProvider);
      return ReminderRepository(
        ref.watch(databaseProvider),
        shouldQueueSync: () => sync.isSignedIn,
        onMutationQueued: sync.schedulePush,
      );
    });

final Provider<TileRepository> tileRepositoryProvider =
    Provider<TileRepository>(
      (Ref ref) => TileRepository(ref.watch(databaseProvider)),
    );

final Provider<PhotoStore> photoStoreProvider = Provider<PhotoStore>(
  (Ref ref) => createPhotoStore(),
);

final catProfileServiceProvider = Provider<CatProfileService>(
  (Ref ref) => CatProfileService(
    ref.watch(catRepositoryProvider),
    ref.watch(recordRepositoryProvider),
    ref.watch(photoStoreProvider),
  ),
);

final catProvider = StreamProvider.autoDispose.family<Cat?, String>(
  (Ref ref, String id) => ref.watch(catRepositoryProvider).watchById(id),
  retry: retryDatabaseRead,
);

final storedPhotoBytesProvider = FutureProvider.autoDispose
    .family<Uint8List?, String>(
      (Ref ref, String path) => ref.watch(photoStoreProvider).readBytes(path),
    );

final Provider<RecordSubmissionService> recordSubmissionServiceProvider =
    Provider<RecordSubmissionService>(
      (Ref ref) => RecordSubmissionService(
        ref.watch(recordRepositoryProvider),
        ref.watch(photoStoreProvider),
      ),
    );

/// 全部未删除的猫。
final StreamProvider<List<Cat>> catsProvider = StreamProvider<List<Cat>>(
  (Ref ref) => ref.watch(catRepositoryProvider).watchAll(),
  retry: retryDatabaseRead,
);

Duration? retryDatabaseRead(int retryCount, Object error) {
  // Missing browser storage needs an explicit database reopen. Automatic
  // backoff would keep the guidance hidden behind AsyncLoading instead.
  if (error is WebPersistenceUnavailable) return null;
  return ProviderContainer.defaultRetry(retryCount, error);
}

/// 当前设备本地自然日零点；由全局时钟跨日/时区变化、前台恢复及下拉刷新主动失效刷新。
final Provider<DateTime> localDayProvider = Provider<DateTime>((Ref ref) {
  final DateTime now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
});

/// 用户手动选中的猫 id。null 表示「还没选过」，此时回退到第一只。
class SelectedCatId extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String id) => state = id;

  void clear() => state = null;
}

final NotifierProvider<SelectedCatId, String?> selectedCatIdProvider =
    NotifierProvider<SelectedCatId, String?>(SelectedCatId.new);

/// 当前展示的猫。
///
/// 选中 id 失效时（猫被删了）自动回退到第一只，而不是让首页空白。
final Provider<Cat?> selectedCatProvider = Provider<Cat?>((Ref ref) {
  final List<Cat> cats = ref.watch(catsProvider).value ?? const <Cat>[];
  if (cats.isEmpty) return null;

  final String? id = ref.watch(selectedCatIdProvider);
  return cats.firstWhereOrNull((Cat c) => c.id == id) ?? cats.first;
});

/// 某只猫的磁贴布局。
final tilesProvider = StreamProvider.family<List<Tile>, String>(
  (Ref ref, String catId) =>
      ref.watch(tileRepositoryProvider).watchForCat(catId),
);

final tileRecordsProvider = StreamProvider.family<List<CatRecord>, TileKey>(
  (Ref ref, TileKey key) =>
      ref.watch(recordRepositoryProvider).watchRecent(key.catId, key.type),
);

final tileRuleProvider = StreamProvider.family<ReminderRule?, TileKey>(
  (Ref ref, TileKey key) =>
      ref.watch(reminderRepositoryProvider).watchRule(key.catId, key.type),
);

/// 一块磁贴该显示什么。null 表示底层数据还在加载。
///
/// 记录流与规则流都就绪后才计算——否则规则尚未到达时会先渲染成
/// 「N 天前」再跳成倒计时环，肉眼可见地闪一下。
final tileStateProvider = Provider.family<TileState?, TileKey>((
  Ref ref,
  TileKey key,
) {
  final AsyncValue<List<CatRecord>> records = ref.watch(
    tileRecordsProvider(key),
  );
  final AsyncValue<ReminderRule?> rule = ref.watch(tileRuleProvider(key));
  final DateTime today = ref.watch(localDayProvider);

  if (!records.hasValue || !rule.hasValue) return null;

  return computeTileState(
    type: key.type,
    records: records.requireValue,
    rule: rule.requireValue,
    now: today,
  );
});

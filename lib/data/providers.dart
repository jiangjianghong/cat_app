import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'db/database.dart';
import 'models/record_type.dart';
import 'models/tile_state.dart';
import 'repositories/cat_repository.dart';
import 'repositories/record_repository.dart';
import 'repositories/reminder_repository.dart';
import 'repositories/tile_repository.dart';
import 'photo/photo_store.dart';
import 'services/record_submission_service.dart';

/// 定位一块磁贴所需的最小信息。
///
/// 用 Dart record 而非自定义类：record 自带结构化相等，
/// Riverpod 的 family 缓存能正确复用，不必手写 == 和 hashCode。
typedef TileKey = ({String catId, RecordType type});

final Provider<AppDatabase> databaseProvider = Provider<AppDatabase>((Ref ref) {
  final AppDatabase db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final Provider<CatRepository> catRepositoryProvider =
    Provider<CatRepository>((Ref ref) => CatRepository(ref.watch(databaseProvider)));

final Provider<RecordRepository> recordRepositoryProvider =
    Provider<RecordRepository>(
        (Ref ref) => RecordRepository(ref.watch(databaseProvider)));

final Provider<ReminderRepository> reminderRepositoryProvider =
    Provider<ReminderRepository>(
        (Ref ref) => ReminderRepository(ref.watch(databaseProvider)));

final Provider<TileRepository> tileRepositoryProvider =
    Provider<TileRepository>(
        (Ref ref) => TileRepository(ref.watch(databaseProvider)));

final Provider<PhotoStore> photoStoreProvider =
    Provider<PhotoStore>((Ref ref) => createPhotoStore());

final Provider<RecordSubmissionService> recordSubmissionServiceProvider =
    Provider<RecordSubmissionService>(
      (Ref ref) => RecordSubmissionService(
        ref.watch(recordRepositoryProvider),
        ref.watch(photoStoreProvider),
      ),
    );

/// 全部未删除的猫。
final StreamProvider<List<Cat>> catsProvider =
    StreamProvider<List<Cat>>((Ref ref) => ref.watch(catRepositoryProvider).watchAll());

/// 用户手动选中的猫 id。null 表示「还没选过」，此时回退到第一只。
class SelectedCatId extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String id) => state = id;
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
  (Ref ref, String catId) => ref.watch(tileRepositoryProvider).watchForCat(catId),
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
final tileStateProvider = Provider.family<TileState?, TileKey>((Ref ref, TileKey key) {
  final AsyncValue<List<CatRecord>> records = ref.watch(tileRecordsProvider(key));
  final AsyncValue<ReminderRule?> rule = ref.watch(tileRuleProvider(key));

  if (!records.hasValue || !rule.hasValue) return null;

  return computeTileState(
    type: key.type,
    records: records.requireValue,
    rule: rule.requireValue,
    now: DateTime.now(),
  );
});

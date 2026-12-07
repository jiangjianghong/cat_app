import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../db/database.dart';
import '../models/enums.dart';
import '../models/record_type.dart';
import 'cat_repository.dart';

/// 首页磁贴布局的唯一写入口。
class TileRepository {
  TileRepository(
    this._db, {
    DateTime Function()? now,
    String Function()? newId,
  })  : _now = now ?? DateTime.now,
        _newId = newId ?? _uuidV4;

  final AppDatabase _db;
  final DateTime Function() _now;
  final String Function() _newId;

  static String _uuidV4() => const Uuid().v4();

  /// 首页格子上限。wide 占 2 格、small 占 1 格。
  static const int maxSlots = 8;

  Stream<List<Tile>> watchForCat(String catId) {
    return (_db.select(_db.tiles)
          ..where((Tiles t) => t.catId.equals(catId) & t.deletedAt.isNull())
          ..orderBy(<OrderClauseGenerator<Tiles>>[
            (Tiles t) => OrderingTerm.asc(t.sortOrder),
          ]))
        .watch();
  }

  Future<List<Tile>> _aliveTiles(String catId) {
    return (_db.select(_db.tiles)
          ..where((Tiles t) => t.catId.equals(catId) & t.deletedAt.isNull())
          ..orderBy(<OrderClauseGenerator<Tiles>>[
            (Tiles t) => OrderingTerm.asc(t.sortOrder),
          ]))
        .get();
  }

  /// 当前已占用的格子数。
  Future<int> usedSlots(String catId) async {
    final List<Tile> tiles = await _aliveTiles(catId);
    return tiles.fold<int>(0, (int sum, Tile t) => sum + t.size.slots);
  }

  /// 加一块磁贴到末尾。
  ///
  /// 返回 false 表示加不下（超出 [maxSlots]）或该类型已在首页——
  /// 调用方据此把抽屉里的 `+` 置灰。不抛异常，因为「加满了」是正常状态而非错误。
  Future<bool> add(
    String catId,
    RecordType type, {
    TileSize size = TileSize.small,
  }) {
    return _db.transaction(() async {
      final Cat? cat = await (_db.select(
        _db.cats,
      )..where((Cats c) => c.id.equals(catId) & c.deletedAt.isNull()))
          .getSingleOrNull();
      if (cat == null) throw CatNotFoundException(catId);

      final List<Tile> tiles = await _aliveTiles(catId);

      if (tiles.any((Tile t) => t.recordType == type.storageKey)) return false;

      final int used = tiles.fold<int>(
        0,
        (int sum, Tile t) => sum + t.size.slots,
      );
      if (used + size.slots > maxSlots) return false;

      final int ts = _now().millisecondsSinceEpoch;
      final int nextOrder = tiles.isEmpty
          ? 0
          : tiles.map((Tile t) => t.sortOrder).reduce(_max) + 1;

      await _db.into(_db.tiles).insert(
        TilesCompanion.insert(
          id: _newId(),
          catId: catId,
          recordType: type.storageKey,
          size: Value<TileSize>(size),
          sortOrder: nextOrder,
          createdAt: ts,
          updatedAt: ts,
        ),
      );
      return true;
    });
  }

  /// 从首页移除。走软删除，靠部分唯一索引的 `WHERE deleted_at IS NULL`
  /// 保证之后还能把同类型加回来。
  Future<void> remove(String catId, RecordType type) async {
    final int ts = _now().millisecondsSinceEpoch;
    await (_db.update(_db.tiles)
          ..where((Tiles t) =>
              t.catId.equals(catId) &
              t.recordType.equals(type.storageKey) &
              t.deletedAt.isNull()))
        .write(
      TilesCompanion(
        deletedAt: Value<int?>(ts),
        updatedAt: Value<int>(ts),
      ),
    );
  }

  /// 按给定的 id 顺序重排。编辑态拖拽结束时调用一次，不是每帧调用。
  Future<void> reorder(List<String> tileIdsInOrder) async {
    final int ts = _now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      for (int i = 0; i < tileIdsInOrder.length; i++) {
        await (_db.update(_db.tiles)
              ..where((Tiles t) => t.id.equals(tileIdsInOrder[i])))
            .write(
          TilesCompanion(
            sortOrder: Value<int>(i),
            updatedAt: Value<int>(ts),
          ),
        );
      }
    });
  }

  /// 切换单块磁贴的大小。返回 false 表示放大后会超出格子上限或目标磁贴已不存在。
  Future<bool> setSize(String catId, String tileId, TileSize size) {
    return _db.transaction(() async {
      final List<Tile> tiles = await _aliveTiles(catId);
      if (!tiles.any((Tile t) => t.id == tileId)) return false;
      final int used = tiles.fold<int>(
        0,
        (int sum, Tile t) =>
            sum + (t.id == tileId ? size.slots : t.size.slots),
      );
      if (used > maxSlots) return false;

      final int ts = _now().millisecondsSinceEpoch;
      await (_db.update(_db.tiles)
            ..where(
              (Tiles t) =>
                  t.id.equals(tileId) &
                  t.catId.equals(catId) &
                  t.deletedAt.isNull(),
            ))
          .write(
        TilesCompanion(
          size: Value<TileSize>(size),
          updatedAt: Value<int>(ts),
        ),
      );
      return true;
    });
  }

  static int _max(int a, int b) => a > b ? a : b;
}

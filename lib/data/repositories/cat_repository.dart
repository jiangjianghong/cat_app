import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:uuid/uuid.dart';

import '../db/database.dart';
import '../models/enums.dart';
import '../models/record_payload.dart';
import '../models/record_type.dart';

class CatNotFoundException implements Exception {
  const CatNotFoundException(this.catId);

  final String catId;

  @override
  String toString() => 'CatNotFoundException: $catId';
}

@immutable
class CatDeletionPreview {
  const CatDeletionPreview({required this.recordCount});

  final int recordCount;
}

@immutable
class DeletedCatData {
  const DeletedCatData({
    required this.cat,
    required this.recordCount,
    required this.photoPaths,
  });

  final Cat cat;
  final int recordCount;
  final Set<String> photoPaths;
}

/// 猫咪数据的唯一写入口。
///
/// 纪律：UI 层不得直连 DAO。二期接云同步时，同步钩子只挂在 Repository 上，
/// UI 一行不改。
class CatRepository {
  /// [now] 与 [newId] 可注入以便测试拿到确定的时间戳与 id。
  CatRepository(
    this._db, {
    DateTime Function()? now,
    String Function()? newId,
    this._shouldQueueSync,
    this._onMutationQueued,
  }) : _now = now ?? DateTime.now,
       _newId = newId ?? _uuidV4;

  final AppDatabase _db;
  final DateTime Function() _now;
  final String Function() _newId;
  final bool Function()? _shouldQueueSync;
  final void Function()? _onMutationQueued;

  Future<void> _enqueueSync(String entityType, String entityId, int ts) async {
    if (_shouldQueueSync?.call() != true) return;
    await _db
        .into(_db.syncOutbox)
        .insertOnConflictUpdate(
          SyncOutboxCompanion.insert(
            entityType: entityType,
            entityId: entityId,
            queuedAt: ts,
            retryCount: const Value<int>(0),
            lastError: const Value<String?>(null),
          ),
        );
  }

  void _notifyQueued() {
    if (_shouldQueueSync?.call() == true) {
      _onMutationQueued?.call();
    }
  }

  static String _uuidV4() => const Uuid().v4();

  /// 新建猫时默认铺的磁贴：体重占宽格，其余三块占小格，共 5 格（上限 8）。
  static const List<(RecordType, TileSize)> _defaultTiles =
      <(RecordType, TileSize)>[
        (RecordType.weight, TileSize.wide),
        (RecordType.dewormInternal, TileSize.small),
        (RecordType.bath, TileSize.small),
        (RecordType.vaccine, TileSize.small),
      ];

  /// 全部未删除的猫，按 sortOrder 升序。
  Stream<List<Cat>> watchAll() {
    return (_db.select(_db.cats)
          ..where((Cats c) => c.deletedAt.isNull())
          ..orderBy(<OrderClauseGenerator<Cats>>[
            (Cats c) => OrderingTerm.asc(c.sortOrder),
          ]))
        .watch();
  }

  Future<Cat?> getById(String id) {
    return (_db.select(_db.cats)
          ..where((Cats c) => c.id.equals(id) & c.deletedAt.isNull()))
        .getSingleOrNull();
  }

  Stream<Cat?> watchById(String id) {
    return (_db.select(_db.cats)
          ..where((Cats c) => c.id.equals(id) & c.deletedAt.isNull()))
        .watchSingleOrNull();
  }

  /// 创建一只猫，并连带铺好默认磁贴与提醒规则。
  ///
  /// 三件事在一个事务里完成：一只没有磁贴的猫会让首页空白，
  /// 一只没有提醒规则的猫会让所有排期型磁贴退化成「N 天前」。
  Future<Cat> create({
    required String name,
    int themeColorIndex = 0,
    DateTime? birthday,
    Gender gender = Gender.unknown,
    String? breed,
    bool isNeutered = false,
    DateTime? adoptedAt,
    String? avatarPath,
    Map<String, int>? defaultIntervals,
  }) async {
    final int ts = _now().millisecondsSinceEpoch;
    final String id = _newId();

    final Cat created = await _db.transaction(() async {
      final int nextOrder = await _maxSortOrder() + 1;

      await _db
          .into(_db.cats)
          .insert(
            CatsCompanion.insert(
              id: id,
              name: name,
              createdAt: ts,
              updatedAt: ts,
              avatarPath: Value<String?>(avatarPath),
              birthday: Value<int?>(birthday?.millisecondsSinceEpoch),
              gender: Value<Gender>(gender),
              breed: Value<String?>(breed),
              isNeutered: Value<bool>(isNeutered),
              adoptedAt: Value<int?>(adoptedAt?.millisecondsSinceEpoch),
              themeColorIndex: Value<int>(themeColorIndex),
              sortOrder: Value<int>(nextOrder),
            ),
          );
      await _enqueueSync('cat', id, ts);

      for (int i = 0; i < _defaultTiles.length; i++) {
        final (RecordType type, TileSize size) = _defaultTiles[i];
        await _db
            .into(_db.tiles)
            .insert(
              TilesCompanion.insert(
                id: _newId(),
                catId: id,
                recordType: type.storageKey,
                size: Value<TileSize>(size),
                sortOrder: i,
                createdAt: ts,
                updatedAt: ts,
              ),
            );
      }

      for (final RecordType type in RecordType.values.where(
        (RecordType t) => t.hasSchedule,
      )) {
        final int? custom = defaultIntervals?[type.storageKey];
        final int intervalDays =
            custom != null && custom >= 1 && custom <= 3650
            ? custom
            : type.defaultIntervalDays!;
        final int advanceDays = intervalDays < 3 ? intervalDays : 3;
        final String ruleId = _newId();
        await _db
            .into(_db.reminderRules)
            .insert(
              ReminderRulesCompanion.insert(
                id: ruleId,
                catId: id,
                recordType: type.storageKey,
                intervalDays: intervalDays,
                advanceDays: Value<int>(advanceDays),
                enabled: Value<bool>(type.defaultReminderEnabled),
                createdAt: ts,
                updatedAt: ts,
              ),
            );
        await _enqueueSync('reminder_rule', ruleId, ts);
      }

      return (await getById(id))!;
    });
    _notifyQueued();
    return created;
  }

  /// Updates only editable profile fields, preserving identity and ordering.
  Future<Cat> update({
    required String id,
    required String name,
    required Gender gender,
    required bool isNeutered,
    required int themeColorIndex,
    required String? avatarPath,
    bool updateAvatar = true,
    DateTime? birthday,
    String? breed,
    DateTime? adoptedAt,
  }) async {
    final int ts = _now().millisecondsSinceEpoch;
    final Cat updated = await _db.transaction(() async {
      final int changed =
          await (_db.update(
            _db.cats,
          )..where((Cats c) => c.id.equals(id) & c.deletedAt.isNull())).write(
            CatsCompanion(
              name: Value<String>(name),
              gender: Value<Gender>(gender),
              isNeutered: Value<bool>(isNeutered),
              themeColorIndex: Value<int>(themeColorIndex),
              avatarPath: updateAvatar
                  ? Value<String?>(avatarPath)
                  : const Value<String?>.absent(),
              birthday: Value<int?>(birthday?.millisecondsSinceEpoch),
              breed: Value<String?>(breed),
              adoptedAt: Value<int?>(adoptedAt?.millisecondsSinceEpoch),
              updatedAt: Value<int>(ts),
            ),
          );
      if (changed != 1) throw CatNotFoundException(id);
      await _enqueueSync('cat', id, ts);
      final Cat? row = await getById(id);
      if (row == null) throw CatNotFoundException(id);
      return row;
    });
    _notifyQueued();
    return updated;
  }

  Future<Set<String>> referencedAvatarPaths() async {
    final List<Cat> cats = await (_db.select(
      _db.cats,
    )..where((Cats c) => c.deletedAt.isNull())).get();
    return <String>{
      for (final Cat cat in cats)
        if (cat.avatarPath?.trim().isNotEmpty ?? false) cat.avatarPath!.trim(),
    };
  }

  Future<CatDeletionPreview> deletionPreview(String catId) {
    return _db.transaction(() async {
      if (await getById(catId) == null) throw CatNotFoundException(catId);
      final Expression<int> count = _db.records.id.count();
      final TypedResult row =
          await (_db.selectOnly(_db.records)
                ..addColumns(<Expression<Object>>[count])
                ..where(
                  _db.records.catId.equals(catId) &
                      _db.records.deletedAt.isNull(),
                ))
              .getSingle();
      return CatDeletionPreview(recordCount: row.read(count) ?? 0);
    });
  }

  /// Reads the asset snapshot and soft-deletes every live related row atomically.
  Future<DeletedCatData> softDeleteCascade(String catId) async {
    final DeletedCatData result = await _db.transaction(() async {
      final Cat? cat = await getById(catId);
      if (cat == null) throw CatNotFoundException(catId);
      final List<CatRecord> records =
          await (_db.select(_db.records)..where(
                (Records r) => r.catId.equals(catId) & r.deletedAt.isNull(),
              ))
              .get();
      final String? avatar = cat.avatarPath?.trim();
      final Set<String> photoPaths = <String>{
        if (avatar != null && avatar.isNotEmpty) avatar,
        for (final CatRecord record in records)
          ...ParsedRecordPayload.parse(record).photoPaths,
      };
      final int timestamp = _now().millisecondsSinceEpoch;
      await (_db.update(
        _db.cats,
      )..where((Cats c) => c.id.equals(catId) & c.deletedAt.isNull())).write(
        CatsCompanion(
          deletedAt: Value<int?>(timestamp),
          updatedAt: Value<int>(timestamp),
        ),
      );
      await (_db.update(
            _db.records,
          )..where((Records r) => r.catId.equals(catId) & r.deletedAt.isNull()))
          .write(
            RecordsCompanion(
              deletedAt: Value<int?>(timestamp),
              updatedAt: Value<int>(timestamp),
            ),
          );
      await (_db.update(_db.tiles)
            ..where((Tiles t) => t.catId.equals(catId) & t.deletedAt.isNull()))
          .write(
            TilesCompanion(
              deletedAt: Value<int?>(timestamp),
              updatedAt: Value<int>(timestamp),
            ),
          );
      await (_db.update(_db.reminderRules)..where(
            (ReminderRules r) => r.catId.equals(catId) & r.deletedAt.isNull(),
          ))
          .write(
            ReminderRulesCompanion(
              deletedAt: Value<int?>(timestamp),
              updatedAt: Value<int>(timestamp),
            ),
          );
      await _enqueueSync('cat', catId, timestamp);
      return DeletedCatData(
        cat: cat,
        recordCount: records.length,
        photoPaths: Set<String>.unmodifiable(photoPaths),
      );
    });
    _notifyQueued();
    return result;
  }

  Future<void> updateCat(Cat cat) async {
    final int ts = _now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      await (_db.update(_db.cats)..where((Cats c) => c.id.equals(cat.id)))
          .write(cat.toCompanion(false).copyWith(updatedAt: Value<int>(ts)));
      await _enqueueSync('cat', cat.id, ts);
    });
    _notifyQueued();
  }

  /// 软删除。行保留在表里只打 deletedAt——硬删除会让二期无法把
  /// 「这行被删了」同步给其他设备。
  Future<void> softDelete(String id) async {
    final int ts = _now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      await (_db.update(
        _db.cats,
      )..where((Cats c) => c.id.equals(id) & c.deletedAt.isNull())).write(
        CatsCompanion(deletedAt: Value<int?>(ts), updatedAt: Value<int>(ts)),
      );
      await _enqueueSync('cat', id, ts);
    });
    _notifyQueued();
  }

  /// 含已删除的猫在内的最大 sortOrder，保证新猫排在最后且不与旧值撞号。
  Future<int> _maxSortOrder() async {
    final Expression<int> maxOrder = _db.cats.sortOrder.max();
    final JoinedSelectStatement<HasResultSet, dynamic> query = _db.selectOnly(
      _db.cats,
    )..addColumns(<Expression<Object>>[maxOrder]);
    final TypedResult? row = await query.getSingleOrNull();
    return row?.read(maxOrder) ?? -1;
  }
}

import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../db/database.dart';
import '../models/record_payload.dart';
import '../models/record_type.dart';
import 'cat_repository.dart' show CatNotFoundException;

/// 记录不存在或已被软删除时抛出。
class RecordNotFoundException implements Exception {
  const RecordNotFoundException(this.recordId);

  final String recordId;

  @override
  String toString() => 'RecordNotFoundException: $recordId';
}

/// 记录数据的唯一写入口。
class RecordRepository {
  RecordRepository(
    this._db, {
    DateTime Function()? now,
    String Function()? newId,
    this._currentUserId,
    this._shouldQueueSync,
    this._onMutationQueued,
  }) : _now = now ?? DateTime.now,
       _newId = newId ?? _uuidV4;

  final AppDatabase _db;
  final DateTime Function() _now;
  final String Function() _newId;
  final String? Function()? _currentUserId;
  final bool Function()? _shouldQueueSync;
  final void Function()? _onMutationQueued;

  Future<void> _enqueueSync(String recordId, int ts) async {
    if (_shouldQueueSync?.call() != true) return;
    await _db
        .into(_db.syncOutbox)
        .insertOnConflictUpdate(
          SyncOutboxCompanion.insert(
            entityType: 'record',
            entityId: recordId,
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

  static final List<String> _knownTypeKeys = RecordType.values
      .map((RecordType type) => type.storageKey)
      .toList(growable: false);

  static String _uuidV4() => const Uuid().v4();

  /// 某猫某类型的最近 [limit] 条记录，按发生时间降序。
  ///
  /// 磁贴只需要 2 条：最新一条显示当前值，上一条用来算趋势箭头。
  Stream<List<CatRecord>> watchRecent(
    String catId,
    RecordType type, {
    int limit = 2,
  }) {
    return (_db.select(_db.records)
          ..where(
            (Records r) =>
                r.catId.equals(catId) &
                r.type.equals(type.storageKey) &
                r.deletedAt.isNull(),
          )
          ..orderBy(_historyOrder)
          ..limit(limit))
        .watch();
  }

  /// 某猫的全部记录，按发生时间降序——档案页的时间线。
  Stream<List<CatRecord>> watchAllForCat(String catId, {int limit = 100}) {
    return (_db.select(_db.records)
          ..where((Records r) => r.catId.equals(catId) & r.deletedAt.isNull())
          ..orderBy(_historyOrder)
          ..limit(limit))
        .watch();
  }

  /// 某猫的已知类型记录时间线，按发生时间、录入时间降序及 id 升序。
  ///
  /// 未知类型在 SQL 层过滤，避免占用 [limit] 窗口后才被展示层丢弃。
  Stream<List<CatRecord>> watchTimeline(String catId, {int limit = 40}) {
    return (_db.select(_db.records)
          ..where(
            (Records r) =>
                r.catId.equals(catId) &
                r.deletedAt.isNull() &
                r.type.isIn(_knownTypeKeys),
          )
          ..orderBy(_historyOrder)
          ..limit(limit))
        .watch();
  }

  /// 某猫某类型的历史记录，按稳定规则降序排列。
  Stream<List<CatRecord>> watchTypeHistory(
    String catId,
    RecordType type, {
    int limit = 40,
  }) {
    return (_db.select(_db.records)
          ..where(
            (Records r) =>
                r.catId.equals(catId) &
                r.type.equals(type.storageKey) &
                r.deletedAt.isNull(),
          )
          ..orderBy(_historyOrder)
          ..limit(limit))
        .watch();
  }

  /// 某猫某类型的范围记录，按发生时间、录入时间和 id 稳定升序排列。
  ///
  /// 时间边界使用半开区间 [startInclusive, endExclusive)，适合自然日范围
  /// 和图表输入；缺省边界表示不限制该侧时间。
  Stream<List<CatRecord>> watchRange(
    String catId,
    RecordType type, {
    DateTime? startInclusive,
    DateTime? endExclusive,
  }) {
    return (_db.select(_db.records)
          ..where(
            (Records r) =>
                r.catId.equals(catId) &
                r.type.equals(type.storageKey) &
                r.deletedAt.isNull() &
                (startInclusive == null
                    ? const Constant<bool>(true)
                    : r.occurredAt.isBiggerOrEqualValue(
                        startInclusive.millisecondsSinceEpoch,
                      )) &
                (endExclusive == null
                    ? const Constant<bool>(true)
                    : r.occurredAt.isSmallerThanValue(
                        endExclusive.millisecondsSinceEpoch,
                      )),
          )
          ..orderBy(_rangeOrder))
        .watch();
  }

  List<OrderClauseGenerator<Records>> get _historyOrder =>
      <OrderClauseGenerator<Records>>[
        (Records r) => OrderingTerm.desc(r.occurredAt),
        (Records r) => OrderingTerm.desc(r.createdAt),
        (Records r) => OrderingTerm.asc(r.id),
      ];

  List<OrderClauseGenerator<Records>> get _rangeOrder =>
      <OrderClauseGenerator<Records>>[
        (Records r) => OrderingTerm.asc(r.occurredAt),
        (Records r) => OrderingTerm.asc(r.createdAt),
        (Records r) => OrderingTerm.asc(r.id),
      ];

  /// 最近使用的文本值，去掉空白后按发生时间去重。
  Stream<List<String>> watchRecentTextValues(
    String catId,
    RecordType type, {
    int limit = 6,
  }) {
    return (_db.select(_db.records)
          ..where(
            (Records r) =>
                r.catId.equals(catId) &
                r.type.equals(type.storageKey) &
                r.deletedAt.isNull() &
                r.textValue.isNotNull(),
          )
          ..orderBy(_historyOrder))
        .watch()
        .map((List<CatRecord> rows) {
          final Set<String> seen = <String>{};
          final List<String> values = <String>[];
          for (final CatRecord row in rows) {
            final String? value = row.textValue?.trim();
            if (value == null || value.isEmpty || !seen.add(value)) continue;
            values.add(value);
            if (values.length == limit) break;
          }
          return values;
        });
  }

  /// 当前记录引用的全部照片逻辑路径，用于启动时清理孤儿文件。
  Future<Set<String>> referencedPhotoPaths() async {
    final List<CatRecord> rows = await (_db.select(
      _db.records,
    )..where((Records r) => r.deletedAt.isNull())).get();
    final Set<String> paths = <String>{};
    for (final CatRecord row in rows) {
      paths.addAll(ParsedRecordPayload.parse(row).photoPaths);
    }
    return paths;
  }

  /// 当前某猫未删除记录引用的照片路径；损坏 JSON 只忽略当前记录。
  Future<Set<String>> referencedPhotoPathsForCat(String catId) async {
    final List<CatRecord> rows =
        await (_db.select(_db.records)..where(
              (Records r) => r.catId.equals(catId) & r.deletedAt.isNull(),
            ))
            .get();
    final Set<String> paths = <String>{};
    for (final CatRecord row in rows) {
      paths.addAll(ParsedRecordPayload.parse(row).photoPaths);
    }
    return paths;
  }

  Future<CatRecord> add({
    required String catId,
    required RecordType type,
    required DateTime occurredAt,
    double? numValue,
    String? textValue,
    Map<String, Object?>? extra,
    List<String>? photoPaths,
  }) async {
    final int ts = _now().millisecondsSinceEpoch;
    final String id = _newId();

    // A photo commit can outlive its dismissed sheet. Serialize this check and
    // insert with cascade deletion so a late save cannot revive deleted data.
    final CatRecord inserted = await _db.transaction(() async {
      final Cat? cat =
          await (_db.select(_db.cats)
                ..where((Cats c) => c.id.equals(catId) & c.deletedAt.isNull()))
              .getSingleOrNull();
      if (cat == null) throw CatNotFoundException(catId);

      await _db
          .into(_db.records)
          .insert(
            RecordsCompanion.insert(
              id: id,
              catId: catId,
              type: type.storageKey,
              occurredAt: occurredAt.millisecondsSinceEpoch,
              numValue: Value<double?>(numValue),
              textValue: Value<String?>(textValue),
              extraJson: Value<String?>(
                extra == null || extra.isEmpty ? null : jsonEncode(extra),
              ),
              photoPaths: Value<String?>(
                photoPaths == null || photoPaths.isEmpty
                    ? null
                    : jsonEncode(photoPaths),
              ),
              createdBy: Value<String?>(_currentUserId?.call()),
              createdAt: ts,
              updatedAt: ts,
            ),
          );
      await _enqueueSync(id, ts);

      return (_db.select(
        _db.records,
      )..where((Records r) => r.id.equals(id))).getSingle();
    });
    _notifyQueued();
    return inserted;
  }

  Future<CatRecord?> getById(String id) {
    return (_db.select(_db.records)
          ..where((Records r) => r.id.equals(id) & r.deletedAt.isNull()))
        .getSingleOrNull();
  }

  Future<({CatRecord record, Set<String> removedPhotoPaths})> update({
    required String id,
    required DateTime occurredAt,
    double? numValue,
    String? textValue,
    Map<String, Object?>? extra,
    List<String>? photoPaths,
  }) async {
    final int ts = _now().millisecondsSinceEpoch;
    final ({CatRecord record, Set<String> removedPhotoPaths}) result = await _db
        .transaction(() async {
          final CatRecord? existing = await getById(id);
          if (existing == null) throw RecordNotFoundException(id);

          final Cat? cat =
              await (_db.select(_db.cats)..where(
                    (Cats c) =>
                        c.id.equals(existing.catId) & c.deletedAt.isNull(),
                  ))
                  .getSingleOrNull();
          if (cat == null) throw CatNotFoundException(existing.catId);

          final Set<String> previousPhotos = ParsedRecordPayload.parse(
            existing,
          ).photoPaths.toSet();
          final List<String> nextPhotos = photoPaths == null
              ? const <String>[]
              : photoPaths
                    .map((String p) => p.trim())
                    .where((String p) => p.isNotEmpty)
                    .toList(growable: false);
          final Set<String> removedPhotos = previousPhotos.difference(
            nextPhotos.toSet(),
          );

          await (_db.update(
            _db.records,
          )..where((Records r) => r.id.equals(id) & r.deletedAt.isNull())).write(
            RecordsCompanion(
              occurredAt: Value<int>(occurredAt.millisecondsSinceEpoch),
              numValue: Value<double?>(numValue),
              textValue: Value<String?>(textValue),
              extraJson: Value<String?>(
                extra == null || extra.isEmpty ? null : jsonEncode(extra),
              ),
              photoPaths: Value<String?>(
                nextPhotos.isEmpty ? null : jsonEncode(nextPhotos),
              ),
              updatedAt: Value<int>(ts),
            ),
          );
          await _enqueueSync(id, ts);

          final CatRecord updated = await (_db.select(
            _db.records,
          )..where((Records r) => r.id.equals(id))).getSingle();
          return (record: updated, removedPhotoPaths: removedPhotos);
        });
    _notifyQueued();
    return result;
  }

  Future<void> softDelete(String id) async {
    final int ts = _now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      await (_db.update(
        _db.records,
      )..where((Records r) => r.id.equals(id) & r.deletedAt.isNull())).write(
        RecordsCompanion(deletedAt: Value<int?>(ts), updatedAt: Value<int>(ts)),
      );
      await _enqueueSync(id, ts);
    });
    _notifyQueued();
  }

  Future<Set<String>> softDeleteAndCollectPhotos(String id) async {
    final int ts = _now().millisecondsSinceEpoch;
    final Set<String> photos = await _db.transaction(() async {
      final CatRecord? existing = await getById(id);
      if (existing == null) throw RecordNotFoundException(id);
      final Set<String> existingPhotos = ParsedRecordPayload.parse(
        existing,
      ).photoPaths.toSet();
      await (_db.update(
        _db.records,
      )..where((Records r) => r.id.equals(id) & r.deletedAt.isNull())).write(
        RecordsCompanion(deletedAt: Value<int?>(ts), updatedAt: Value<int>(ts)),
      );
      await _enqueueSync(id, ts);
      return existingPhotos;
    });
    _notifyQueued();
    return photos;
  }
}

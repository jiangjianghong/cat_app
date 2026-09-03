import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../db/database.dart';
import '../models/record_type.dart';

/// 记录数据的唯一写入口。
class RecordRepository {
  RecordRepository(
    this._db, {
    DateTime Function()? now,
    String Function()? newId,
  }) : _now = now ?? DateTime.now,
       _newId = newId ?? _uuidV4;

  final AppDatabase _db;
  final DateTime Function() _now;
  final String Function() _newId;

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
          ..orderBy(<OrderClauseGenerator<Records>>[
            (Records r) => OrderingTerm.desc(r.occurredAt),
          ])
          ..limit(limit))
        .watch();
  }

  /// 某猫的全部记录，按发生时间降序——档案页的时间线。
  Stream<List<CatRecord>> watchAllForCat(String catId, {int limit = 100}) {
    return (_db.select(_db.records)
          ..where((Records r) => r.catId.equals(catId) & r.deletedAt.isNull())
          ..orderBy(<OrderClauseGenerator<Records>>[
            (Records r) => OrderingTerm.desc(r.occurredAt),
          ])
          ..limit(limit))
        .watch();
  }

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
          ..orderBy(<OrderClauseGenerator<Records>>[
            (Records r) => OrderingTerm.desc(r.occurredAt),
          ]))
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
      final String? json = row.photoPaths;
      if (json == null || json.isEmpty) continue;
      try {
        final Object? decoded = jsonDecode(json);
        if (decoded is List) {
          paths.addAll(decoded.whereType<String>());
        }
      } on FormatException {
        // 损坏的旧记录不应阻塞启动；对应文件会被孤儿清理回收。
      }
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
            createdAt: ts,
            updatedAt: ts,
          ),
        );

    return (_db.select(
      _db.records,
    )..where((Records r) => r.id.equals(id))).getSingle();
  }

  Future<void> softDelete(String id) async {
    final int ts = _now().millisecondsSinceEpoch;
    await (_db.update(
      _db.records,
    )..where((Records r) => r.id.equals(id))).write(
      RecordsCompanion(deletedAt: Value<int?>(ts), updatedAt: Value<int>(ts)),
    );
  }
}

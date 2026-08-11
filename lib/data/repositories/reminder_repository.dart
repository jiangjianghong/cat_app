import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../db/database.dart';
import '../models/record_type.dart';

/// 提醒规则的唯一写入口。
class ReminderRepository {
  ReminderRepository(
    this._db, {
    DateTime Function()? now,
    String Function()? newId,
  })  : _now = now ?? DateTime.now,
        _newId = newId ?? _uuidV4;

  final AppDatabase _db;
  final DateTime Function() _now;
  final String Function() _newId;

  static String _uuidV4() => const Uuid().v4();

  /// 某猫某类型的规则；没有则推 null。
  Stream<ReminderRule?> watchRule(String catId, RecordType type) {
    return (_db.select(_db.reminderRules)
          ..where((ReminderRules r) =>
              r.catId.equals(catId) &
              r.recordType.equals(type.storageKey) &
              r.deletedAt.isNull()))
        .watchSingleOrNull();
  }

  Stream<List<ReminderRule>> watchAllForCat(String catId) {
    return (_db.select(_db.reminderRules)
          ..where((ReminderRules r) =>
              r.catId.equals(catId) & r.deletedAt.isNull()))
        .watch();
  }

  /// 写入或更新规则。
  ///
  /// 走 upsert 而非无脑插入：`(cat_id, record_type)` 上有部分唯一索引，
  /// 重复插入会被数据库拒绝。
  Future<void> upsert({
    required String catId,
    required RecordType type,
    required int intervalDays,
    required bool enabled,
    int advanceDays = 3,
  }) async {
    final int ts = _now().millisecondsSinceEpoch;
    final ReminderRule? existing = await (_db.select(_db.reminderRules)
          ..where((ReminderRules r) =>
              r.catId.equals(catId) &
              r.recordType.equals(type.storageKey) &
              r.deletedAt.isNull()))
        .getSingleOrNull();

    if (existing == null) {
      await _db.into(_db.reminderRules).insert(
            ReminderRulesCompanion.insert(
              id: _newId(),
              catId: catId,
              recordType: type.storageKey,
              intervalDays: intervalDays,
              advanceDays: Value<int>(advanceDays),
              enabled: Value<bool>(enabled),
              createdAt: ts,
              updatedAt: ts,
            ),
          );
      return;
    }

    await (_db.update(_db.reminderRules)
          ..where((ReminderRules r) => r.id.equals(existing.id)))
        .write(
      ReminderRulesCompanion(
        intervalDays: Value<int>(intervalDays),
        advanceDays: Value<int>(advanceDays),
        enabled: Value<bool>(enabled),
        updatedAt: Value<int>(ts),
      ),
    );
  }
}

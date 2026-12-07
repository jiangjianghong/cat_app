import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../db/database.dart';
import '../models/record_type.dart';
import '../models/reminder_schedule.dart';
import 'cat_repository.dart' show CatNotFoundException;

/// 提醒规则的唯一写入口。
class ReminderRepository {
  ReminderRepository(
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

  Future<void> _enqueueSync(String ruleId, int ts) async {
    if (_shouldQueueSync?.call() != true) return;
    await _db
        .into(_db.syncOutbox)
        .insertOnConflictUpdate(
          SyncOutboxCompanion.insert(
            entityType: 'reminder_rule',
            entityId: ruleId,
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

  static final List<String> _scheduleTypeKeys = RecordType.values
      .where((RecordType type) => type.display == TileDisplayKind.schedule)
      .map((RecordType type) => type.storageKey)
      .toList(growable: false);

  /// 某猫某类型的规则；没有则推 null。
  Stream<ReminderRule?> watchRule(String catId, RecordType type) {
    return _watchRules(
      catId: catId,
      type: type,
    ).map((List<ReminderRule> rows) => rows.isEmpty ? null : rows.single);
  }

  Stream<List<ReminderRule>> watchAllForCat(String catId) {
    return _watchRules(catId: catId);
  }

  /// 所有存活猫的已知排期规则，包括暂时禁用的规则。
  Stream<List<ReminderRule>> watchAll() => _watchRules();

  Stream<List<ReminderRule>> _watchRules({String? catId, RecordType? type}) {
    final query =
        _db.select(_db.reminderRules).join([
            innerJoin(_db.cats, _db.cats.id.equalsExp(_db.reminderRules.catId)),
          ])
          ..where(
            _db.cats.deletedAt.isNull() &
                _db.reminderRules.deletedAt.isNull() &
                _db.reminderRules.recordType.isIn(_scheduleTypeKeys),
          )
          ..orderBy(<OrderingTerm>[OrderingTerm.asc(_db.reminderRules.id)]);
    if (catId != null) query.where(_db.reminderRules.catId.equals(catId));
    if (type != null) {
      query.where(_db.reminderRules.recordType.equals(type.storageKey));
    }
    return query.watch().map(
      (List<TypedResult> rows) => rows
          .map((TypedResult row) => row.readTable(_db.reminderRules))
          .toList(growable: false),
    );
  }

  /// 有效启用规则及最近记录；每条规则最多从数据库读一条历史。
  ///
  /// 左联接保留从未记录过的规则。相关子查询使用历史索引筛选记录，
  /// 相同发生时间按录入时间降序、id 升序稳定选出唯一一条。
  Stream<List<ReminderScheduleEntry>> watchSchedule() {
    final candidate = _db.alias(_db.records, 'reminder_latest_candidate');
    final latestId = _db.selectOnly(candidate)
      ..addColumns(<Expression<Object>>[candidate.id])
      ..where(
        candidate.catId.equalsExp(_db.reminderRules.catId) &
            candidate.type.equalsExp(_db.reminderRules.recordType) &
            candidate.deletedAt.isNull(),
      )
      ..orderBy(<OrderingTerm>[
        OrderingTerm.desc(candidate.occurredAt),
        OrderingTerm.desc(candidate.createdAt),
        OrderingTerm.asc(candidate.id),
      ])
      ..limit(1);
    final query =
        _db.select(_db.reminderRules).join([
            innerJoin(_db.cats, _db.cats.id.equalsExp(_db.reminderRules.catId)),
            leftOuterJoin(
              _db.records,
              _db.records.id.equalsExp(subqueryExpression<String>(latestId)),
            ),
          ])
          ..where(
            _db.cats.deletedAt.isNull() &
                _db.reminderRules.deletedAt.isNull() &
                _db.reminderRules.enabled.equals(true) &
                _db.reminderRules.recordType.isIn(_scheduleTypeKeys) &
                _db.reminderRules.intervalDays.isBetweenValues(1, 3650) &
                _db.reminderRules.advanceDays.isBiggerOrEqualValue(0) &
                _db.reminderRules.advanceDays.isSmallerOrEqual(
                  _db.reminderRules.intervalDays,
                ),
          )
          ..orderBy(<OrderingTerm>[OrderingTerm.asc(_db.reminderRules.id)]);

    return query.watch().map(
      (List<TypedResult> rows) => rows
          .map((TypedResult row) {
            final ReminderRule rule = row.readTable(_db.reminderRules);
            final Cat cat = row.readTable(_db.cats);
            final CatRecord? latest = row.readTableOrNull(_db.records);
            return ReminderScheduleEntry(
              catId: cat.id,
              catName: cat.name,
              ruleId: rule.id,
              type: RecordType.fromStorageKey(rule.recordType)!,
              intervalDays: rule.intervalDays,
              advanceDays: rule.advanceDays,
              latestOccurredAt: latest == null
                  ? null
                  : DateTime.fromMillisecondsSinceEpoch(latest.occurredAt),
              latestRecordId: latest?.id,
            );
          })
          .toList(growable: false),
    );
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
    if (type.display != TileDisplayKind.schedule) {
      throw ArgumentError.value(type, 'type', '数值类型不支持周期提醒');
    }
    if (intervalDays < 1 || intervalDays > 3650) {
      throw ArgumentError.value(intervalDays, 'intervalDays', '须为 1–3650 天');
    }
    if (advanceDays < 0 || advanceDays > intervalDays) {
      throw ArgumentError.value(advanceDays, 'advanceDays', '须在 0 与周期天数之间');
    }

    await _db.transaction(() async {
      final Cat? cat =
          await (_db.select(_db.cats)
                ..where((Cats c) => c.id.equals(catId) & c.deletedAt.isNull()))
              .getSingleOrNull();
      if (cat == null) throw CatNotFoundException(catId);

      final int ts = _now().millisecondsSinceEpoch;
      final ReminderRule? existing =
          await (_db.select(_db.reminderRules)..where(
                (ReminderRules r) =>
                    r.catId.equals(catId) &
                    r.recordType.equals(type.storageKey) &
                    r.deletedAt.isNull(),
              ))
              .getSingleOrNull();

      if (existing == null) {
        final String newRuleId = _newId();
        await _db
            .into(_db.reminderRules)
            .insert(
              ReminderRulesCompanion.insert(
                id: newRuleId,
                catId: catId,
                recordType: type.storageKey,
                intervalDays: intervalDays,
                advanceDays: Value<int>(advanceDays),
                enabled: Value<bool>(enabled),
                createdAt: ts,
                updatedAt: ts,
              ),
            );
        await _enqueueSync(newRuleId, ts);
        return;
      }

      await (_db.update(
        _db.reminderRules,
      )..where((ReminderRules r) => r.id.equals(existing.id))).write(
        ReminderRulesCompanion(
          intervalDays: Value<int>(intervalDays),
          advanceDays: Value<int>(advanceDays),
          enabled: Value<bool>(enabled),
          updatedAt: Value<int>(ts),
        ),
      );
      await _enqueueSync(existing.id, ts);
    });
    _notifyQueued();
  }

  /// 将某类型的周期配置一次性应用到全部未删除猫咪（适合多猫家庭统一调整外驱等周期）。
  Future<int> upsertForAllCats({
    required RecordType type,
    required int intervalDays,
    required bool enabled,
    int advanceDays = 3,
  }) async {
    if (type.display != TileDisplayKind.schedule) {
      throw ArgumentError.value(type, 'type', '数值类型不支持周期提醒');
    }
    if (intervalDays < 1 || intervalDays > 3650) {
      throw ArgumentError.value(intervalDays, 'intervalDays', '须为 1–3650 天');
    }
    if (advanceDays < 0 || advanceDays > intervalDays) {
      throw ArgumentError.value(advanceDays, 'advanceDays', '须在 0 与周期天数之间');
    }

    final int updatedCount = await _db.transaction(() async {
      final List<Cat> cats = await (_db.select(
        _db.cats,
      )..where((Cats c) => c.deletedAt.isNull())).get();
      if (cats.isEmpty) return 0;

      final int ts = _now().millisecondsSinceEpoch;
      for (final Cat cat in cats) {
        final ReminderRule? existing =
            await (_db.select(_db.reminderRules)..where(
                  (ReminderRules r) =>
                      r.catId.equals(cat.id) &
                      r.recordType.equals(type.storageKey) &
                      r.deletedAt.isNull(),
                ))
                .getSingleOrNull();
        if (existing == null) {
          final String newRuleId = _newId();
          await _db
              .into(_db.reminderRules)
              .insert(
                ReminderRulesCompanion.insert(
                  id: newRuleId,
                  catId: cat.id,
                  recordType: type.storageKey,
                  intervalDays: intervalDays,
                  advanceDays: Value<int>(advanceDays),
                  enabled: Value<bool>(enabled),
                  createdAt: ts,
                  updatedAt: ts,
                ),
              );
          await _enqueueSync(newRuleId, ts);
        } else {
          await (_db.update(
            _db.reminderRules,
          )..where((ReminderRules r) => r.id.equals(existing.id))).write(
            ReminderRulesCompanion(
              intervalDays: Value<int>(intervalDays),
              advanceDays: Value<int>(advanceDays),
              enabled: Value<bool>(enabled),
              updatedAt: Value<int>(ts),
            ),
          );
          await _enqueueSync(existing.id, ts);
        }
      }
      return cats.length;
    });
    if (updatedCount > 0) _notifyQueued();
    return updatedCount;
  }

  /// 将默认周期模板同步到全部存活猫咪：保留每只猫现有的提醒开关与合法提前天数，
  /// 仅更新周期天数（原提前天数超过新周期时自动钳制）。
  Future<int> applyDefaultIntervalsToAllCats(
    Map<RecordType, int> intervals,
  ) async {
    for (final MapEntry<RecordType, int> entry in intervals.entries) {
      if (entry.key.display != TileDisplayKind.schedule) {
        throw ArgumentError.value(entry.key, 'intervals', '数值类型不支持周期提醒');
      }
      if (entry.value < 1 || entry.value > 3650) {
        throw ArgumentError.value(entry.value, 'intervals', '须为 1–3650 天');
      }
    }
    if (intervals.isEmpty) return 0;

    final int updatedCount = await _db.transaction(() async {
      final List<Cat> cats = await (_db.select(
        _db.cats,
      )..where((Cats c) => c.deletedAt.isNull())).get();
      if (cats.isEmpty) return 0;

      final int ts = _now().millisecondsSinceEpoch;
      for (final Cat cat in cats) {
        for (final MapEntry<RecordType, int> entry in intervals.entries) {
          final RecordType type = entry.key;
          final int intervalDays = entry.value;
          final ReminderRule? existing =
              await (_db.select(_db.reminderRules)..where(
                    (ReminderRules r) =>
                        r.catId.equals(cat.id) &
                        r.recordType.equals(type.storageKey) &
                        r.deletedAt.isNull(),
                  ))
                  .getSingleOrNull();
          if (existing == null) {
            final int advanceDays = intervalDays < 3 ? intervalDays : 3;
            final String newRuleId = _newId();
            await _db
                .into(_db.reminderRules)
                .insert(
                  ReminderRulesCompanion.insert(
                    id: newRuleId,
                    catId: cat.id,
                    recordType: type.storageKey,
                    intervalDays: intervalDays,
                    advanceDays: Value<int>(advanceDays),
                    enabled: Value<bool>(type.defaultReminderEnabled),
                    createdAt: ts,
                    updatedAt: ts,
                  ),
                );
            await _enqueueSync(newRuleId, ts);
          } else {
            final int nextAdvance = existing.advanceDays > intervalDays
                ? intervalDays
                : existing.advanceDays;
            await (_db.update(
              _db.reminderRules,
            )..where((ReminderRules r) => r.id.equals(existing.id))).write(
              ReminderRulesCompanion(
                intervalDays: Value<int>(intervalDays),
                advanceDays: Value<int>(nextAdvance),
                updatedAt: Value<int>(ts),
              ),
            );
            await _enqueueSync(existing.id, ts);
          }
        }
      }
      return cats.length;
    });
    if (updatedCount > 0) _notifyQueued();
    return updatedCount;
  }
}

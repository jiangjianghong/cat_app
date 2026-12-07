import 'dart:async';

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/models/reminder_schedule.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/reminder_repository.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late ReminderRepository repository;
  late int nextId;
  final DateTime fixedNow = DateTime(2026, 11, 30, 10);

  Future<void> insertCat(String id, {bool deleted = false}) async {
    await db
        .into(db.cats)
        .insert(
          CatsCompanion.insert(
            id: id,
            name: '猫 $id',
            createdAt: 1,
            updatedAt: 1,
            deletedAt: Value<int?>(deleted ? 2 : null),
          ),
        );
  }

  Future<void> insertRule(
    String id, {
    String catId = 'cat',
    String type = 'bath',
    int intervalDays = 30,
    int advanceDays = 3,
    bool enabled = true,
    bool deleted = false,
  }) async {
    await db
        .into(db.reminderRules)
        .insert(
          ReminderRulesCompanion.insert(
            id: id,
            catId: catId,
            recordType: type,
            intervalDays: intervalDays,
            advanceDays: Value<int>(advanceDays),
            enabled: Value<bool>(enabled),
            createdAt: 1,
            updatedAt: 1,
            deletedAt: Value<int?>(deleted ? 2 : null),
          ),
        );
  }

  Future<void> insertRecord(
    String id, {
    required DateTime occurredAt,
    String catId = 'cat',
    String type = 'bath',
    int createdAt = 1,
    bool deleted = false,
  }) async {
    await db
        .into(db.records)
        .insert(
          RecordsCompanion.insert(
            id: id,
            catId: catId,
            type: type,
            occurredAt: occurredAt.millisecondsSinceEpoch,
            createdAt: createdAt,
            updatedAt: createdAt,
            deletedAt: Value<int?>(deleted ? 2 : null),
          ),
        );
  }

  setUp(() async {
    db = createTestDatabase();
    nextId = 0;
    repository = ReminderRepository(
      db,
      now: () => fixedNow,
      newId: () => 'generated-${nextId++}',
    );
    await insertCat('cat');
  });

  tearDown(() => db.close());

  group('upsert', () {
    test('新建和更新保持同一行，更新不覆盖创建时间', () async {
      await insertRule('existing');
      await repository.upsert(
        catId: 'cat',
        type: RecordType.bath,
        intervalDays: 14,
        advanceDays: 0,
        enabled: false,
      );
      final List<ReminderRule> rows = await db.select(db.reminderRules).get();
      expect(rows, hasLength(1));
      expect(rows.single.id, 'existing');
      expect(rows.single.createdAt, 1);
      expect(rows.single.updatedAt, fixedNow.millisecondsSinceEpoch);
      expect(rows.single.intervalDays, 14);
      expect(rows.single.advanceDays, 0);
      expect(rows.single.enabled, isFalse);
      expect(nextId, 0);
    });

    test('允许周期上下界与提前天数两端', () async {
      await repository.upsert(
        catId: 'cat',
        type: RecordType.diary,
        intervalDays: 1,
        advanceDays: 0,
        enabled: true,
      );
      expect(
        (await repository.watchRule('cat', RecordType.diary).first)!
            .intervalDays,
        1,
      );
      await repository.upsert(
        catId: 'cat',
        type: RecordType.diary,
        intervalDays: 3650,
        advanceDays: 3650,
        enabled: true,
      );
      final ReminderRule rule = (await repository
          .watchRule('cat', RecordType.diary)
          .first)!;
      expect(rule.intervalDays, 3650);
      expect(rule.advanceDays, 3650);
    });

    test('非法参数既不插入，也不覆盖已有规则', () async {
      await insertRule('existing');
      final ReminderRule before =
          (await db.select(db.reminderRules).get()).single;
      final List<(RecordType, int, int)> invalid = <(RecordType, int, int)>[
        (RecordType.bath, 0, 0),
        (RecordType.bath, -1, 0),
        (RecordType.bath, 3651, 3),
        (RecordType.bath, 30, -1),
        (RecordType.bath, 30, 31),
        (RecordType.weight, 30, 3),
        (RecordType.temperature, 30, 3),
      ];
      for (final (RecordType type, int interval, int advance) in invalid) {
        await expectLater(
          repository.upsert(
            catId: 'cat',
            type: type,
            intervalDays: interval,
            advanceDays: advance,
            enabled: false,
          ),
          throwsArgumentError,
        );
        expect(await db.select(db.reminderRules).get(), <ReminderRule>[before]);
      }
      expect(nextId, 0);
    });

    test('不存在的猫与软删除猫都不能新建规则', () async {
      await insertCat('deleted', deleted: true);
      for (final String catId in <String>['missing', 'deleted']) {
        await expectLater(
          repository.upsert(
            catId: catId,
            type: RecordType.bath,
            intervalDays: 30,
            enabled: true,
          ),
          throwsA(isA<CatNotFoundException>()),
        );
      }
      expect(await db.select(db.reminderRules).get(), isEmpty);
      expect(nextId, 0);
    });

    test('迟到的保存不能更新已软删除猫的存活规则', () async {
      await insertCat('deleted', deleted: true);
      await insertRule('old', catId: 'deleted');
      final ReminderRule before =
          (await db.select(db.reminderRules).get()).single;
      await expectLater(
        repository.upsert(
          catId: 'deleted',
          type: RecordType.bath,
          intervalDays: 60,
          enabled: false,
        ),
        throwsA(isA<CatNotFoundException>()),
      );
      expect(await db.select(db.reminderRules).get(), <ReminderRule>[before]);
    });

    test('并发新建同一猫和类型只留下一个存活规则', () async {
      final ReminderRepository anotherRepository = ReminderRepository(
        db,
        now: () => fixedNow,
        newId: () => 'other-${nextId++}',
      );
      await Future.wait<void>(
        List<Future<void>>.generate(20, (int i) {
          return (i.isEven ? repository : anotherRepository).upsert(
            catId: 'cat',
            type: RecordType.diary,
            intervalDays: 30 + i,
            enabled: true,
          );
        }),
      );
      final List<ReminderRule> rows = await db.select(db.reminderRules).get();
      expect(rows, hasLength(1));
      expect(rows.single.recordType, 'diary');
      expect(rows.single.intervalDays, inInclusiveRange(30, 49));
      expect(nextId, 1);
    });

    test('软删除旧规则后可新建而不复活旧行', () async {
      await insertRule('deleted-rule', deleted: true);
      await repository.upsert(
        catId: 'cat',
        type: RecordType.bath,
        intervalDays: 60,
        enabled: true,
      );
      final List<ReminderRule> rows = await db.select(db.reminderRules).get();
      expect(rows, hasLength(2));
      expect(
        rows.singleWhere((ReminderRule r) => r.id == 'deleted-rule').deletedAt,
        isNotNull,
      );
      final List<ReminderRule> alive = await repository.watchAll().first;
      expect(alive, hasLength(1));
      expect(alive.single.id, 'generated-0');
    });
  });

  group('watchAll', () {
    test('仅保留存活猫、存活规则与已知排期类型，禁用规则仍可见', () async {
      await insertCat('deleted', deleted: true);
      await insertRule('enabled');
      await insertRule('disabled', type: 'diary', enabled: false);
      await insertRule('deleted-rule', type: 'vaccine', deleted: true);
      await insertRule('deleted-cat', catId: 'deleted');
      await insertRule('unknown', type: 'future-type');
      await insertRule('value', type: 'weight');
      final List<ReminderRule> rules = await repository.watchAll().first;
      expect(
        rules.map((ReminderRule rule) => rule.id),
        unorderedEquals(<String>['enabled', 'disabled']),
      );
      expect(await repository.watchAllForCat('deleted').first, isEmpty);
      expect(
        await repository.watchRule('deleted', RecordType.bath).first,
        isNull,
      );
    });

    test('猫被软删除时流移除其规则，即使规则行仍未删除', () async {
      await insertRule('enabled');
      final StreamIterator<List<ReminderRule>> iterator =
          StreamIterator<List<ReminderRule>>(repository.watchAll());
      addTearDown(iterator.cancel);
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current, hasLength(1));
      await (db.update(db.cats)..where((Cats c) => c.id.equals('cat'))).write(
        const CatsCompanion(deletedAt: Value<int?>(2)),
      );
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current, isEmpty);
    });
  });

  group('watchSchedule', () {
    test('无记录仍返回规则，带猫名且不编造日期', () async {
      await insertRule('enabled');
      final ReminderScheduleEntry entry =
          (await repository.watchSchedule().first).single;
      expect(entry.catId, 'cat');
      expect(entry.catName, '猫 cat');
      expect(entry.ruleId, 'enabled');
      expect(entry.type, RecordType.bath);
      expect(entry.intervalDays, 30);
      expect(entry.advanceDays, 3);
      expect(entry.latestRecordId, isNull);
      expect(entry.latestOccurredAt, isNull);
      expect(entry.dueAt, isNull);
    });

    test('按发生时间、录入时间、id 唯一选取最近未删除记录', () async {
      await insertRule('enabled');
      await insertCat('other');
      final DateTime latest = DateTime(2026, 11, 29, 23);
      await insertRecord('older', occurredAt: DateTime(2026, 11, 20));
      await insertRecord('first-created', occurredAt: latest, createdAt: 3);
      await insertRecord('z-tie', occurredAt: latest, createdAt: 4);
      await insertRecord('a-tie', occurredAt: latest, createdAt: 4);
      await insertRecord(
        'deleted-newer',
        occurredAt: DateTime(2026, 12, 1),
        deleted: true,
      );
      await insertRecord(
        'other-cat',
        catId: 'other',
        occurredAt: DateTime(2026, 12, 2),
      );
      await insertRecord(
        'other-type',
        type: 'vaccine',
        occurredAt: DateTime(2026, 12, 3),
      );
      final ReminderScheduleEntry entry =
          (await repository.watchSchedule().first).single;
      expect(entry.latestRecordId, 'a-tie');
      expect(entry.latestOccurredAt, latest);
    });

    test('每个猫和类型各取一条记录，全部记录软删除时保留无记录规则', () async {
      await insertCat('other');
      await insertRule('bath');
      await insertRule('diary', type: 'diary');
      await insertRule('other-bath', catId: 'other');
      await insertRecord('bath-record', occurredAt: DateTime(2026, 11, 1));
      await insertRecord(
        'diary-deleted-record',
        type: 'diary',
        occurredAt: DateTime(2026, 11, 2),
        deleted: true,
      );
      await insertRecord(
        'other-bath-record',
        catId: 'other',
        occurredAt: DateTime(2026, 11, 3),
      );
      final Map<String, ReminderScheduleEntry> entries =
          <String, ReminderScheduleEntry>{
            for (final ReminderScheduleEntry entry
                in await repository.watchSchedule().first)
              entry.ruleId: entry,
          };
      expect(entries, hasLength(3));
      expect(entries['bath']!.latestRecordId, 'bath-record');
      expect(entries['diary']!.latestRecordId, isNull);
      expect(entries['other-bath']!.latestRecordId, 'other-bath-record');
    });

    test('过滤禁用、软删、未知、数值与非法周期规则', () async {
      await insertCat('deleted', deleted: true);
      await insertRule('valid');
      await insertRule('disabled', type: 'diary', enabled: false);
      await insertRule('deleted-rule', type: 'vaccine', deleted: true);
      await insertRule('deleted-cat', catId: 'deleted');
      await insertRule('unknown', type: 'future-type');
      await insertRule('value', type: 'weight');
      await insertRule('zero', type: 'nailTrim', intervalDays: 0);
      await insertRule('too-long', type: 'checkup', intervalDays: 3651);
      await insertRule('negative-advance', type: 'brushing', advanceDays: -1);
      await insertRule('too-early', type: 'earCleaning', advanceDays: 31);
      final List<ReminderScheduleEntry> entries = await repository
          .watchSchedule()
          .first;
      expect(entries, hasLength(1));
      expect(entries.single.ruleId, 'valid');
    });

    test('新增与软删除最近记录会更新调度流', () async {
      await insertRule('enabled');
      final StreamIterator<List<ReminderScheduleEntry>> iterator =
          StreamIterator<List<ReminderScheduleEntry>>(
            repository.watchSchedule(),
          );
      addTearDown(iterator.cancel);
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current.single.latestOccurredAt, isNull);
      final DateTime latest = DateTime(2026, 11, 29, 23);
      await insertRecord('new', occurredAt: latest);
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current.single.latestOccurredAt, latest);
      await (db.update(db.records)..where((Records r) => r.id.equals('new')))
          .write(const RecordsCompanion(deletedAt: Value<int?>(2)));
      expect(await iterator.moveNext(), isTrue);
      expect(iterator.current.single.latestOccurredAt, isNull);
    });
  });
}

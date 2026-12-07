import 'dart:async';

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late CatRepository repo;

  final DateTime fixedNow = DateTime(2026, 7, 31, 10, 0);

  setUp(() {
    db = createTestDatabase();
    repo = CatRepository(db, now: () => fixedNow);
  });

  tearDown(() async {
    await db.close();
  });

  group('创建与查询', () {
    test('创建后能查到', () async {
      await repo.create(name: '咕噜');

      final List<Cat> cats = await repo.watchAll().first;
      expect(cats, hasLength(1));
      expect(cats.single.name, '咕噜');
    });

    test('时间戳取自注入的 now，可被测试控制', () async {
      final Cat cat = await repo.create(name: '咕噜');
      expect(cat.createdAt, fixedNow.millisecondsSinceEpoch);
      expect(cat.updatedAt, fixedNow.millisecondsSinceEpoch);
      expect(cat.deletedAt, isNull);
    });

    test('多只猫按 sortOrder 递增排列', () async {
      await repo.create(name: '咕噜');
      await repo.create(name: '黑炭');
      await repo.create(name: '奶米');

      final List<Cat> cats = await repo.watchAll().first;
      expect(cats.map((Cat c) => c.name).toList(), <String>['咕噜', '黑炭', '奶米']);
      expect(cats[0].sortOrder, lessThan(cats[1].sortOrder));
      expect(cats[1].sortOrder, lessThan(cats[2].sortOrder));
    });

    test('getById 取到指定猫，不存在返回 null', () async {
      final Cat cat = await repo.create(name: '咕噜');
      expect((await repo.getById(cat.id))?.name, '咕噜');
      expect(await repo.getById('nonexistent'), isNull);
    });
  });

  group('创建猫时自动铺默认配置', () {
    test('默认给 4 块磁贴，体重为宽磁贴', () async {
      final Cat cat = await repo.create(name: '咕噜');

      final List<Tile> tiles =
          await (db.select(db.tiles)
                ..where((Tiles t) => t.catId.equals(cat.id))
                ..orderBy(<OrderClauseGenerator<Tiles>>[
                  (Tiles t) => OrderingTerm.asc(t.sortOrder),
                ]))
              .get();

      expect(tiles, hasLength(4));
      expect(tiles.map((Tile t) => t.recordType).toList(), <String>[
        'weight',
        'dewormInternal',
        'bath',
        'vaccine',
      ]);
      expect(tiles.first.size, TileSize.wide);
      expect(tiles.skip(1).every((Tile t) => t.size == TileSize.small), isTrue);
    });

    test('默认磁贴总格数为 5，未超过 8 格上限', () async {
      final Cat cat = await repo.create(name: '咕噜');
      final List<Tile> tiles = await (db.select(
        db.tiles,
      )..where((Tiles t) => t.catId.equals(cat.id))).get();

      final int slots = tiles.fold(0, (int sum, Tile t) => sum + t.size.slots);
      expect(slots, 5);
      expect(slots, lessThanOrEqualTo(8));
    });

    test('为每种有周期的类型建提醒规则', () async {
      final Cat cat = await repo.create(name: '咕噜');

      final List<ReminderRule> rules = await (db.select(
        db.reminderRules,
      )..where((ReminderRules r) => r.catId.equals(cat.id))).get();

      final List<RecordType> scheduled = RecordType.values
          .where((RecordType t) => t.hasSchedule)
          .toList();
      expect(rules, hasLength(scheduled.length));
      expect(
        rules.map((ReminderRule r) => r.recordType).toSet(),
        scheduled.map((RecordType t) => t.storageKey).toSet(),
      );
    });

    test('规则的周期值与 enabled 取自类型元数据', () async {
      final Cat cat = await repo.create(name: '咕噜');
      final List<ReminderRule> rules = await (db.select(
        db.reminderRules,
      )..where((ReminderRules r) => r.catId.equals(cat.id))).get();

      final Map<String, ReminderRule> byType = <String, ReminderRule>{
        for (final ReminderRule r in rules) r.recordType: r,
      };

      expect(byType['dewormInternal']!.intervalDays, 90);
      expect(byType['dewormInternal']!.enabled, isTrue);
      expect(byType['vaccine']!.intervalDays, 365);
      expect(byType['vaccine']!.enabled, isTrue);

      // 洗澡和换猫砂有周期概念，但不替用户决定要不要提醒
      expect(byType['bath']!.intervalDays, 30);
      expect(byType['bath']!.enabled, isFalse);
      expect(byType['litterChange']!.enabled, isFalse);
    });

    test('两只猫各自拥有独立的磁贴与规则', () async {
      final Cat a = await repo.create(name: '咕噜');
      final Cat b = await repo.create(name: '黑炭');

      for (final Cat cat in <Cat>[a, b]) {
        final List<Tile> tiles = await (db.select(
          db.tiles,
        )..where((Tiles t) => t.catId.equals(cat.id))).get();
        expect(tiles, hasLength(4), reason: '${cat.name} 应有自己的 4 块磁贴');
      }
    });
  });

  group('软删除', () {
    test('删除后不出现在 watchAll 里', () async {
      final Cat cat = await repo.create(name: '咕噜');
      await repo.softDelete(cat.id);

      expect(await repo.watchAll().first, isEmpty);
    });

    test('行仍在表里，只是打了 deletedAt', () async {
      // 硬删除会让二期无法把「这行被删了」同步给其他设备。
      final Cat cat = await repo.create(name: '咕噜');
      await repo.softDelete(cat.id);

      final Cat row = await (db.select(
        db.cats,
      )..where((Cats c) => c.id.equals(cat.id))).getSingle();
      expect(row.deletedAt, isNotNull);
    });

    test('删除后 getById 返回 null', () async {
      final Cat cat = await repo.create(name: '咕噜');
      await repo.softDelete(cat.id);
      expect(await repo.getById(cat.id), isNull);
    });
  });

  group('资料更新与头像引用', () {
    test('字段级更新保留身份、创建时间和排序，并可清空可选字段', () async {
      final Cat original = await repo.create(name: '咕噜');
      final DateTime later = fixedNow.add(const Duration(days: 1));
      final CatRepository editing = CatRepository(db, now: () => later);

      final Cat updated = await editing.update(
        id: original.id,
        name: '黑炭',
        gender: Gender.male,
        isNeutered: true,
        themeColorIndex: 2,
        avatarPath: 'photos/avatar.jpg',
        birthday: DateTime(2024, 1, 1),
        breed: '中华田园猫',
        adoptedAt: DateTime(2024, 3, 1),
      );

      expect(updated.id, original.id);
      expect(updated.createdAt, original.createdAt);
      expect(updated.sortOrder, original.sortOrder);
      expect(updated.updatedAt, later.millisecondsSinceEpoch);
      expect(updated.deletedAt, isNull);
      expect(updated.name, '黑炭');
      expect(updated.gender, Gender.male);
      expect(updated.isNeutered, isTrue);
      expect(updated.themeColorIndex, 2);
      expect(updated.avatarPath, 'photos/avatar.jpg');
      expect(updated.birthday, DateTime(2024, 1, 1).millisecondsSinceEpoch);
      expect(updated.breed, '中华田园猫');
      expect(updated.adoptedAt, DateTime(2024, 3, 1).millisecondsSinceEpoch);

      final Cat cleared = await editing.update(
        id: original.id,
        name: '黑炭',
        gender: Gender.unknown,
        isNeutered: false,
        themeColorIndex: 0,
        avatarPath: null,
      );
      expect(cleared.avatarPath, isNull);
      expect(cleared.birthday, isNull);
      expect(cleared.breed, isNull);
      expect(cleared.adoptedAt, isNull);
      expect(cleared.isNeutered, isFalse);
    });

    test('watchById 推动更新和删除，缺失对象返回 null', () async {
      final Cat cat = await repo.create(name: '咕噜');
      final List<Cat?> emissions = <Cat?>[];
      final StreamSubscription<Cat?> subscription = repo
          .watchById(cat.id)
          .listen(emissions.add);
      addTearDown(subscription.cancel);
      await pumpEventQueue();
      expect(emissions.single?.name, '咕噜');

      await repo.update(
        id: cat.id,
        name: '黑炭',
        gender: Gender.male,
        isNeutered: true,
        themeColorIndex: 2,
        avatarPath: 'photos/avatar.jpg',
      );
      await pumpEventQueue();
      expect(emissions.last?.name, '黑炭');
      await repo.softDeleteCascade(cat.id);
      await pumpEventQueue();
      expect(emissions.last, isNull);
      expect(await repo.watchById('missing').first, isNull);
    });

    test('更新不存在或已删除的猫抛出稳定异常，不恢复旧行', () async {
      final Cat cat = await repo.create(name: '咕噜');
      await repo.softDelete(cat.id);
      for (final String id in <String>['missing', cat.id]) {
        await expectLater(
          repo.update(
            id: id,
            name: '不应写入',
            gender: Gender.unknown,
            isNeutered: false,
            themeColorIndex: 0,
            avatarPath: null,
          ),
          throwsA(
            isA<CatNotFoundException>().having(
              (CatNotFoundException error) => error.catId,
              'catId',
              id,
            ),
          ),
        );
      }
      final Cat row = await (db.select(
        db.cats,
      )..where((Cats c) => c.id.equals(cat.id))).getSingle();
      expect(row.name, '咕噜');
      expect(row.deletedAt, isNotNull);
    });

    test('头像引用排除空路径和已删除猫，并去重', () async {
      await repo.create(name: '一', avatarPath: 'photos/shared.jpg');
      await repo.create(name: '二', avatarPath: ' photos/shared.jpg ');
      await repo.create(name: '三', avatarPath: '   ');
      await repo.create(name: '四');
      final Cat deleted = await repo.create(
        name: '五',
        avatarPath: 'photos/deleted.jpg',
      );
      await repo.softDelete(deleted.id);

      expect(await repo.referencedAvatarPaths(), <String>{'photos/shared.jpg'});
    });
  });

  group('事务创建与级联软删除', () {
    test('默认配置插入失败时猫和已插入配置一起回滚', () async {
      await db.customStatement('''
        CREATE TRIGGER fail_default_rule BEFORE INSERT ON reminder_rules
        BEGIN SELECT RAISE(ABORT, 'forced failure'); END
      ''');

      await expectLater(repo.create(name: '咕噜'), throwsA(anything));
      expect(await db.select(db.cats).get(), isEmpty);
      expect(await db.select(db.tiles).get(), isEmpty);
      expect(await db.select(db.reminderRules).get(), isEmpty);
    });

    test('删除预览只统计该猫未删除记录，包括未知类型', () async {
      final Cat cat = await repo.create(name: '咕噜');
      final Cat other = await repo.create(name: '黑炭');
      await insertRecord(db, catId: cat.id, id: 'alive');
      await insertRecord(db, catId: cat.id, id: 'unknown', type: 'futureType');
      await insertRecord(db, catId: cat.id, id: 'deleted', deletedAt: 1);
      await insertRecord(db, catId: other.id, id: 'other');

      expect((await repo.deletionPreview(cat.id)).recordCount, 2);
    });

    test('删除事务重新读取资料和照片，四表使用同一时间戳并保留旧删除标记', () async {
      final Cat cat = await repo.create(
        name: '咕噜',
        avatarPath: 'photos/before.jpg',
      );
      final Cat other = await repo.create(name: '黑炭');
      await insertRecord(
        db,
        catId: cat.id,
        id: 'already-deleted',
        photoPaths: '["photos/deleted.jpg"]',
        deletedAt: 42,
      );
      expect((await repo.deletionPreview(cat.id)).recordCount, 0);
      await repo.update(
        id: cat.id,
        name: cat.name,
        gender: cat.gender,
        isNeutered: cat.isNeutered,
        themeColorIndex: cat.themeColorIndex,
        avatarPath: 'photos/current.jpg',
      );
      await insertRecord(
        db,
        catId: cat.id,
        id: 'alive',
        photoPaths: '["photos/record.jpg",null," photos/current.jpg ","",7]',
      );
      await insertRecord(
        db,
        catId: cat.id,
        id: 'broken',
        photoPaths: '{broken',
      );
      await insertRecord(db, catId: other.id, id: 'other');
      final DateTime later = fixedNow.add(const Duration(days: 1));
      final CatRepository deleting = CatRepository(db, now: () => later);

      final DeletedCatData result = await deleting.softDeleteCascade(cat.id);

      expect(result.cat.avatarPath, 'photos/current.jpg');
      expect(result.cat.deletedAt, isNull);
      expect(result.recordCount, 2);
      expect(result.photoPaths, <String>{
        'photos/current.jpg',
        'photos/record.jpg',
      });
      expect(() => result.photoPaths.add('changed'), throwsUnsupportedError);
      expect(await repo.getById(cat.id), isNull);
      expect(await repo.getById(other.id), isNotNull);
      final int timestamp = later.millisecondsSinceEpoch;
      final Cat deletedCat = await (db.select(
        db.cats,
      )..where((Cats c) => c.id.equals(cat.id))).getSingle();
      expect(deletedCat.deletedAt, timestamp);
      expect(deletedCat.updatedAt, timestamp);
      final List<CatRecord> records = await (db.select(
        db.records,
      )..where((Records r) => r.catId.equals(cat.id))).get();
      expect(records, hasLength(3));
      for (final CatRecord row in records) {
        if (row.id == 'already-deleted') {
          expect(row.deletedAt, 42);
          expect(row.updatedAt, 0);
        } else {
          expect(row.deletedAt, timestamp);
          expect(row.updatedAt, timestamp);
        }
      }
      final List<Tile> tiles = await (db.select(
        db.tiles,
      )..where((Tiles t) => t.catId.equals(cat.id))).get();
      expect(tiles, hasLength(4));
      expect(
        tiles.every(
          (Tile t) => t.deletedAt == timestamp && t.updatedAt == timestamp,
        ),
        isTrue,
      );
      final List<ReminderRule> reminders = await (db.select(
        db.reminderRules,
      )..where((ReminderRules r) => r.catId.equals(cat.id))).get();
      expect(reminders, isNotEmpty);
      expect(
        reminders.every(
          (ReminderRule r) =>
              r.deletedAt == timestamp && r.updatedAt == timestamp,
        ),
        isTrue,
      );
      expect(
        (await (db.select(
          db.records,
        )..where((Records r) => r.id.equals('other'))).getSingle()).deletedAt,
        isNull,
      );
    });

    for (final String table in <String>[
      'cats',
      'records',
      'tiles',
      'reminder_rules',
    ]) {
      test('$table 更新失败时四表全部回滚', () async {
        final Cat cat = await repo.create(name: '咕噜');
        await insertRecord(db, catId: cat.id, id: 'record');
        await db.customStatement('''
          CREATE TRIGGER fail_delete BEFORE UPDATE OF deleted_at ON $table
          BEGIN SELECT RAISE(ABORT, 'forced failure'); END
        ''');

        await expectLater(repo.softDeleteCascade(cat.id), throwsA(anything));

        expect(await repo.getById(cat.id), isNotNull);
        expect(
          (await db.select(db.records).get()).every(
            (CatRecord r) => r.deletedAt == null,
          ),
          isTrue,
        );
        expect(
          (await db.select(db.tiles).get()).every(
            (Tile t) => t.deletedAt == null,
          ),
          isTrue,
        );
        expect(
          (await db.select(db.reminderRules).get()).every(
            (ReminderRule r) => r.deletedAt == null,
          ),
          isTrue,
        );
      });
    }

    test('不存在或已删除的猫不能预览或重复级联删除', () async {
      final Cat cat = await repo.create(name: '咕噜');
      await repo.softDeleteCascade(cat.id);
      for (final String id in <String>['missing', cat.id]) {
        await expectLater(
          repo.deletionPreview(id),
          throwsA(isA<CatNotFoundException>()),
        );
        await expectLater(
          repo.softDeleteCascade(id),
          throwsA(isA<CatNotFoundException>()),
        );
      }
    });
  });

  group('响应式', () {
    test('新增猫会推送到已有的 stream 订阅', () async {
      final List<List<Cat>> emissions = <List<Cat>>[];
      final StreamSubscription<List<Cat>> sub = repo.watchAll().listen(
        emissions.add,
      );

      // 必须先等首次 emission 落地，否则 create 会赶在订阅生效前完成，
      // 首帧就直接是「已有一只猫」，测不到增量推送。
      await pumpEventQueue();
      expect(emissions, hasLength(1));
      expect(emissions.first, isEmpty);

      await repo.create(name: '咕噜');
      await pumpEventQueue();

      expect(emissions.length, greaterThanOrEqualTo(2));
      expect(emissions.last, hasLength(1));
      expect(emissions.last.single.name, '咕噜');

      await sub.cancel();
    });
  });
}

Future<void> insertRecord(
  AppDatabase db, {
  required String catId,
  required String id,
  String type = 'diary',
  String? photoPaths,
  int? deletedAt,
}) async {
  await db
      .into(db.records)
      .insert(
        RecordsCompanion.insert(
          id: id,
          catId: catId,
          type: type,
          occurredAt: 0,
          createdAt: 0,
          updatedAt: 0,
          photoPaths: Value<String?>(photoPaths),
          deletedAt: Value<int?>(deletedAt),
        ),
      );
}

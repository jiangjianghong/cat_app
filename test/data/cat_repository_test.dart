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

      final List<Tile> tiles = await (db.select(db.tiles)
            ..where((Tiles t) => t.catId.equals(cat.id))
            ..orderBy(<OrderClauseGenerator<Tiles>>[
              (Tiles t) => OrderingTerm.asc(t.sortOrder),
            ]))
          .get();

      expect(tiles, hasLength(4));
      expect(
        tiles.map((Tile t) => t.recordType).toList(),
        <String>['weight', 'dewormInternal', 'bath', 'vaccine'],
      );
      expect(tiles.first.size, TileSize.wide);
      expect(tiles.skip(1).every((Tile t) => t.size == TileSize.small), isTrue);
    });

    test('默认磁贴总格数为 5，未超过 8 格上限', () async {
      final Cat cat = await repo.create(name: '咕噜');
      final List<Tile> tiles = await (db.select(db.tiles)
            ..where((Tiles t) => t.catId.equals(cat.id)))
          .get();

      final int slots = tiles.fold(
        0,
        (int sum, Tile t) => sum + t.size.slots,
      );
      expect(slots, 5);
      expect(slots, lessThanOrEqualTo(8));
    });

    test('为每种有周期的类型建提醒规则', () async {
      final Cat cat = await repo.create(name: '咕噜');

      final List<ReminderRule> rules = await (db.select(db.reminderRules)
            ..where((ReminderRules r) => r.catId.equals(cat.id)))
          .get();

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
      final List<ReminderRule> rules = await (db.select(db.reminderRules)
            ..where((ReminderRules r) => r.catId.equals(cat.id)))
          .get();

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
        final List<Tile> tiles = await (db.select(db.tiles)
              ..where((Tiles t) => t.catId.equals(cat.id)))
            .get();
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

      final Cat row = await (db.select(db.cats)
            ..where((Cats c) => c.id.equals(cat.id)))
          .getSingle();
      expect(row.deletedAt, isNotNull);
    });

    test('删除后 getById 返回 null', () async {
      final Cat cat = await repo.create(name: '咕噜');
      await repo.softDelete(cat.id);
      expect(await repo.getById(cat.id), isNull);
    });
  });

  group('响应式', () {
    test('新增猫会推送到已有的 stream 订阅', () async {
      final List<List<Cat>> emissions = <List<Cat>>[];
      final StreamSubscription<List<Cat>> sub =
          repo.watchAll().listen(emissions.add);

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

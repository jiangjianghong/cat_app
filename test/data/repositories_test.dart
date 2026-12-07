import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/data/repositories/reminder_repository.dart';
import 'package:cat_app/data/repositories/tile_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late CatRepository cats;
  late RecordRepository records;
  late ReminderRepository reminders;
  late TileRepository tiles;
  late String catId;

  final DateTime fixedNow = DateTime(2026, 7, 31, 10, 0);

  setUp(() async {
    db = createTestDatabase();
    cats = CatRepository(db, now: () => fixedNow);
    records = RecordRepository(db, now: () => fixedNow);
    reminders = ReminderRepository(db, now: () => fixedNow);
    tiles = TileRepository(db, now: () => fixedNow);
    catId = (await cats.create(name: '咕噜')).id;
  });

  tearDown(() async {
    await db.close();
  });

  group('RecordRepository', () {
    test('watchRecent 按发生时间降序', () async {
      await records.add(
        catId: catId,
        type: RecordType.weight,
        occurredAt: DateTime(2026, 7, 20),
        numValue: 4.0,
      );
      await records.add(
        catId: catId,
        type: RecordType.weight,
        occurredAt: DateTime(2026, 7, 30),
        numValue: 4.2,
      );

      final List<CatRecord> rows =
          await records.watchRecent(catId, RecordType.weight).first;
      expect(rows.map((CatRecord r) => r.numValue).toList(), <double>[4.2, 4.0]);
    });

    test('watchRecent 默认只取 2 条——磁贴只需要当前值和趋势', () async {
      for (int i = 1; i <= 5; i++) {
        await records.add(
          catId: catId,
          type: RecordType.weight,
          occurredAt: DateTime(2026, 7, i),
          numValue: 4.0 + i,
        );
      }
      expect(
        await records.watchRecent(catId, RecordType.weight).first,
        hasLength(2),
      );
      expect(
        await records.watchRecent(catId, RecordType.weight, limit: 10).first,
        hasLength(5),
      );
    });

    test('只返回指定类型的记录', () async {
      await records.add(
        catId: catId,
        type: RecordType.weight,
        occurredAt: DateTime(2026, 7, 30),
        numValue: 4.2,
      );
      await records.add(
        catId: catId,
        type: RecordType.bath,
        occurredAt: DateTime(2026, 7, 29),
      );

      expect(
        await records.watchRecent(catId, RecordType.weight).first,
        hasLength(1),
      );
      expect(
        await records.watchRecent(catId, RecordType.bath).first,
        hasLength(1),
      );
    });

    test('软删除的记录不再出现', () async {
      final CatRecord r = await records.add(
        catId: catId,
        type: RecordType.weight,
        occurredAt: DateTime(2026, 7, 30),
        numValue: 4.2,
      );
      await records.softDelete(r.id);
      expect(await records.watchRecent(catId, RecordType.weight).first, isEmpty);
    });

    test('extra 与 photoPaths 以 JSON 存储，空集合存 null', () async {
      final CatRecord withExtra = await records.add(
        catId: catId,
        type: RecordType.vaccine,
        occurredAt: DateTime(2026, 7, 30),
        extra: <String, Object?>{'kind': '猫三联'},
        photoPaths: <String>['photos/a.jpg'],
      );
      expect(withExtra.extraJson, '{"kind":"猫三联"}');
      expect(withExtra.photoPaths, '["photos/a.jpg"]');

      final CatRecord bare = await records.add(
        catId: catId,
        type: RecordType.bath,
        occurredAt: DateTime(2026, 7, 30),
        extra: const <String, Object?>{},
        photoPaths: const <String>[],
      );
      expect(bare.extraJson, isNull);
      expect(bare.photoPaths, isNull);
    });
  });

  group('ReminderRepository', () {
    test('watchRule 取到创建猫时自动生成的规则', () async {
      final ReminderRule? r =
          await reminders.watchRule(catId, RecordType.dewormInternal).first;
      expect(r, isNotNull);
      expect(r!.intervalDays, 90);
    });

    test('无周期的类型没有规则', () async {
      expect(
        await reminders.watchRule(catId, RecordType.diary).first,
        isNull,
      );
    });

    test('upsert 更新已有规则而非插入重复行', () async {
      await reminders.upsert(
        catId: catId,
        type: RecordType.dewormInternal,
        intervalDays: 60,
        enabled: false,
      );

      final ReminderRule? r =
          await reminders.watchRule(catId, RecordType.dewormInternal).first;
      expect(r!.intervalDays, 60);
      expect(r.enabled, isFalse);

      final List<ReminderRule> all = await reminders.watchAllForCat(catId).first;
      expect(
        all.where((ReminderRule x) => x.recordType == 'dewormInternal'),
        hasLength(1),
      );
    });

    test('upsert 能为原本无周期的类型新建规则', () async {
      await reminders.upsert(
        catId: catId,
        type: RecordType.diary,
        intervalDays: 7,
        enabled: true,
      );
      final ReminderRule? r =
          await reminders.watchRule(catId, RecordType.diary).first;
      expect(r!.intervalDays, 7);
    });
  });

  group('TileRepository', () {
    test('默认磁贴占 5 格', () async {
      expect(await tiles.usedSlots(catId), 5);
    });

    test('加一块新磁贴排在末尾', () async {
      expect(await tiles.add(catId, RecordType.nailTrim), isTrue);

      final List<Tile> list = await tiles.watchForCat(catId).first;
      expect(list.last.recordType, 'nailTrim');
      expect(list, hasLength(5));
    });

    test('重复添加同类型返回 false', () async {
      expect(await tiles.add(catId, RecordType.weight), isFalse);
    });

    test('不限制首屏磁贴数量，可添加超过 8 格及全部类型', () async {
      // 已占 5 格，继续添加所有其余类型均可成功
      for (final RecordType type in RecordType.values) {
        if (<RecordType>{
          RecordType.weight,
          RecordType.dewormInternal,
          RecordType.bath,
          RecordType.vaccine,
        }.contains(type)) {
          continue;
        }
        expect(await tiles.add(catId, type), isTrue);
      }
      expect(await tiles.watchForCat(catId).first, hasLength(RecordType.values.length));
      expect(await tiles.usedSlots(catId), greaterThan(8));
    });

    test('支持在已超过 8 格时继续添加宽磁贴', () async {
      expect(await tiles.add(catId, RecordType.nailTrim), isTrue); // 6
      expect(await tiles.add(catId, RecordType.brushing), isTrue); // 7
      expect(
        await tiles.add(catId, RecordType.diary, size: TileSize.wide),
        isTrue,
      ); // 9
      expect(await tiles.usedSlots(catId), 9);
    });

    test('移除后可以重新加回同一类型', () async {
      await tiles.remove(catId, RecordType.bath);
      expect(await tiles.watchForCat(catId).first, hasLength(3));

      expect(await tiles.add(catId, RecordType.bath), isTrue);
      expect(await tiles.watchForCat(catId).first, hasLength(4));
    });

    test('reorder 按给定顺序写回 sortOrder', () async {
      final List<Tile> before = await tiles.watchForCat(catId).first;
      final List<String> reversed =
          before.map((Tile t) => t.id).toList().reversed.toList();

      await tiles.reorder(reversed);

      final List<Tile> after = await tiles.watchForCat(catId).first;
      expect(after.map((Tile t) => t.id).toList(), reversed);
      expect(
        after.map((Tile t) => t.recordType).toList(),
        <String>['vaccine', 'bath', 'dewormInternal', 'weight'],
      );
    });

    test('setSize 在超过 8 格时仍可自由放大为宽磁贴', () async {
      await tiles.add(catId, RecordType.nailTrim); // 6
      await tiles.add(catId, RecordType.brushing); // 7
      await tiles.add(catId, RecordType.diary); // 8

      final Tile small = (await tiles.watchForCat(catId).first)
          .firstWhere((Tile t) => t.recordType == 'bath');

      expect(await tiles.setSize(catId, small.id, TileSize.wide), isTrue);

      final Tile after = (await tiles.watchForCat(catId).first)
          .firstWhere((Tile t) => t.id == small.id);
      expect(after.size, TileSize.wide);
      expect(await tiles.usedSlots(catId), 9);
    });

    test('setSize 在格子够时生效', () async {
      final Tile bath = (await tiles.watchForCat(catId).first)
          .firstWhere((Tile t) => t.recordType == 'bath');

      expect(await tiles.setSize(catId, bath.id, TileSize.wide), isTrue);
      expect(await tiles.usedSlots(catId), 6);
    });
  });
}

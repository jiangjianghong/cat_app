import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
// drift 也导出顶层 isNull()，与 matcher 的 isNull 重名。
// 这里只用到 Expression.isNull() 方法，所以隐藏 drift 的顶层版本。
import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

/// 这组测试同时承担两个职责：
/// 1. 验证本机（Windows）能加载 sqlite3 原生库并跑 Drift 内存数据库
/// 2. 锁死三条 schema 层的约束，它们无法在 Dart 侧防御
void main() {
  late AppDatabase db;

  setUp(() {
    db = createTestDatabase();
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> insertCat(String id) async {
    await db.into(db.cats).insert(
          CatsCompanion.insert(
            id: id,
            name: '测试猫$id',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
  }

  test('能建表、插入并查回', () async {
    await insertCat('c1');

    final List<Cat> cats = await db.select(db.cats).get();
    expect(cats, hasLength(1));
    expect(cats.single.name, '测试猫c1');
    // 未指定的列走默认值
    expect(cats.single.gender, Gender.unknown);
    expect(cats.single.themeColorIndex, 0);
    expect(cats.single.deletedAt, isNull);
  });

  test('记录表的数据类叫 CatRecord，不与 Dart 内置 Record 冲突', () async {
    await insertCat('c1');
    await db.into(db.records).insert(
          RecordsCompanion.insert(
            id: 'r1',
            catId: 'c1',
            type: 'weight',
            occurredAt: 1000,
            numValue: const Value<double>(4.2),
            createdAt: 0,
            updatedAt: 0,
          ),
        );

    final List<CatRecord> rows = await db.select(db.records).get();
    expect(rows.single.numValue, 4.2);
  });

  test('外键约束生效：不存在的猫无法挂记录', () async {
    await expectLater(
      db.into(db.records).insert(
            RecordsCompanion.insert(
              id: 'r1',
              catId: 'nonexistent',
              type: 'weight',
              occurredAt: 1000,
              createdAt: 0,
              updatedAt: 0,
            ),
          ),
      throwsA(isA<Exception>()),
    );
  });

  group('部分唯一索引', () {
    test('同一只猫的同一类型不能有两块存活磁贴', () async {
      await insertCat('c1');
      await db.into(db.tiles).insert(
            TilesCompanion.insert(
              id: 't1',
              catId: 'c1',
              recordType: 'weight',
              sortOrder: 0,
              createdAt: 0,
              updatedAt: 0,
            ),
          );

      await expectLater(
        db.into(db.tiles).insert(
              TilesCompanion.insert(
                id: 't2',
                catId: 'c1',
                recordType: 'weight',
                sortOrder: 1,
                createdAt: 0,
                updatedAt: 0,
              ),
            ),
        throwsA(isA<Exception>()),
      );
    });

    test('软删除后可以重新添加同类型磁贴', () async {
      // 这正是索引要带 WHERE deleted_at IS NULL 的原因：
      // 用户「移除磁贴再加回来」是常规操作，不该被唯一约束拒绝。
      await insertCat('c1');
      await db.into(db.tiles).insert(
            TilesCompanion.insert(
              id: 't1',
              catId: 'c1',
              recordType: 'weight',
              sortOrder: 0,
              createdAt: 0,
              updatedAt: 0,
            ),
          );

      await (db.update(db.tiles)..where((Tiles t) => t.id.equals('t1')))
          .write(const TilesCompanion(deletedAt: Value<int?>(999)));

      await db.into(db.tiles).insert(
            TilesCompanion.insert(
              id: 't2',
              catId: 'c1',
              recordType: 'weight',
              sortOrder: 0,
              createdAt: 0,
              updatedAt: 0,
            ),
          );

      final List<Tile> alive = await (db.select(db.tiles)
            ..where((Tiles t) => t.deletedAt.isNull()))
          .get();
      expect(alive, hasLength(1));
      expect(alive.single.id, 't2');
    });

    test('不同猫可以各有一块同类型磁贴', () async {
      await insertCat('c1');
      await insertCat('c2');
      for (final String cat in <String>['c1', 'c2']) {
        await db.into(db.tiles).insert(
              TilesCompanion.insert(
                id: 'tile_$cat',
                catId: cat,
                recordType: 'weight',
                sortOrder: 0,
                createdAt: 0,
                updatedAt: 0,
              ),
            );
      }
      expect(await db.select(db.tiles).get(), hasLength(2));
    });
  });

  test('磁贴尺寸以枚举存取', () async {
    await insertCat('c1');
    await db.into(db.tiles).insert(
          TilesCompanion.insert(
            id: 't1',
            catId: 'c1',
            recordType: 'weight',
            size: const Value<TileSize>(TileSize.wide),
            sortOrder: 0,
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    final Tile tile = await db.select(db.tiles).getSingle();
    expect(tile.size, TileSize.wide);
    expect(tile.size.slots, 2);
  });
}

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late CatRepository cats;
  late RecordRepository records;
  late String catId;
  late String otherCatId;

  final DateTime fixedNow = DateTime(2026, 9, 8, 12);

  setUp(() async {
    db = createTestDatabase();
    cats = CatRepository(db, now: () => fixedNow);
    records = RecordRepository(db, now: () => fixedNow);
    catId = (await cats.create(name: '咕噜')).id;
    otherCatId = (await cats.create(name: '黑炭')).id;
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> insertRawRecord({
    required String id,
    required String ownerId,
    required String type,
    required DateTime occurredAt,
    int createdAt = 2000,
    int? deletedAt,
    String? photoPaths,
  }) async {
    await db
        .into(db.records)
        .insert(
          RecordsCompanion.insert(
            id: id,
            catId: ownerId,
            type: type,
            occurredAt: occurredAt.millisecondsSinceEpoch,
            createdAt: createdAt,
            updatedAt: createdAt,
            deletedAt: Value<int?>(deletedAt),
            photoPaths: Value<String?>(photoPaths),
          ),
        );
  }

  group('RecordRepository history queries', () {
    test('同时间按 id 升序，未知类型不占时间线 limit', () async {
      final DateTime occurredAt = DateTime(2026, 9, 1);
      await insertRawRecord(
        id: 'a-unknown',
        ownerId: catId,
        type: 'futureType',
        occurredAt: occurredAt,
      );
      await insertRawRecord(
        id: 'r-c',
        ownerId: catId,
        type: RecordType.weight.storageKey,
        occurredAt: occurredAt,
      );
      await insertRawRecord(
        id: 'r-a',
        ownerId: catId,
        type: RecordType.bath.storageKey,
        occurredAt: occurredAt,
      );
      await insertRawRecord(
        id: 'r-b',
        ownerId: catId,
        type: RecordType.vaccine.storageKey,
        occurredAt: occurredAt,
      );

      final List<CatRecord> rows = await records
          .watchTimeline(catId, limit: 3)
          .first;

      expect(rows.map((CatRecord row) => row.id), <String>[
        'r-a',
        'r-b',
        'r-c',
      ]);
    });

    test('时间线排除软删除记录和其他猫的记录', () async {
      final DateTime occurredAt = DateTime(2026, 9, 1);
      await insertRawRecord(
        id: 'deleted',
        ownerId: catId,
        type: RecordType.bath.storageKey,
        occurredAt: occurredAt,
        deletedAt: fixedNow.millisecondsSinceEpoch,
      );
      await insertRawRecord(
        id: 'other-cat',
        ownerId: otherCatId,
        type: RecordType.bath.storageKey,
        occurredAt: occurredAt,
      );
      await insertRawRecord(
        id: 'alive',
        ownerId: catId,
        type: RecordType.bath.storageKey,
        occurredAt: occurredAt,
      );

      final List<CatRecord> rows = await records.watchTimeline(catId).first;

      expect(rows.map((CatRecord row) => row.id), <String>['alive']);
    });

    test('单类型历史只返回指定类型并采用稳定降序', () async {
      final DateTime occurredAt = DateTime(2026, 9, 1);
      await insertRawRecord(
        id: 'r-c',
        ownerId: catId,
        type: RecordType.weight.storageKey,
        occurredAt: occurredAt,
      );
      await insertRawRecord(
        id: 'r-a',
        ownerId: catId,
        type: RecordType.weight.storageKey,
        occurredAt: occurredAt,
      );
      await insertRawRecord(
        id: 'other-type',
        ownerId: catId,
        type: RecordType.bath.storageKey,
        occurredAt: occurredAt,
      );

      final List<CatRecord> rows = await records
          .watchTypeHistory(catId, RecordType.weight)
          .first;

      expect(rows.map((CatRecord row) => row.id), <String>['r-a', 'r-c']);
    });

    test('范围查询包含开始但排除结束，并按时间升序', () async {
      final DateTime start = DateTime(2026, 9, 1);
      final DateTime end = DateTime(2026, 9, 3);
      await insertRawRecord(
        id: 'before',
        ownerId: catId,
        type: RecordType.weight.storageKey,
        occurredAt: start.subtract(const Duration(milliseconds: 1)),
      );
      await insertRawRecord(
        id: 'last',
        ownerId: catId,
        type: RecordType.weight.storageKey,
        occurredAt: end.subtract(const Duration(milliseconds: 1)),
      );
      await insertRawRecord(
        id: 'start',
        ownerId: catId,
        type: RecordType.weight.storageKey,
        occurredAt: start,
      );
      await insertRawRecord(
        id: 'end',
        ownerId: catId,
        type: RecordType.weight.storageKey,
        occurredAt: end,
      );

      final List<CatRecord> rows = await records
          .watchRange(
            catId,
            RecordType.weight,
            startInclusive: start,
            endExclusive: end,
          )
          .first;

      expect(rows.map((CatRecord row) => row.id), <String>['start', 'last']);
    });

    test('单猫照片引用容忍损坏 JSON 并排除已删除记录', () async {
      await insertRawRecord(
        id: 'valid',
        ownerId: catId,
        type: RecordType.diary.storageKey,
        occurredAt: fixedNow,
        photoPaths: '["photos/a.jpg", "", 1, "photos/b.jpg"]',
      );
      await insertRawRecord(
        id: 'malformed',
        ownerId: catId,
        type: RecordType.diary.storageKey,
        occurredAt: fixedNow,
        photoPaths: '{broken',
      );
      await insertRawRecord(
        id: 'deleted',
        ownerId: catId,
        type: RecordType.diary.storageKey,
        occurredAt: fixedNow,
        deletedAt: fixedNow.millisecondsSinceEpoch,
        photoPaths: '["photos/deleted.jpg"]',
      );
      await insertRawRecord(
        id: 'other-cat',
        ownerId: otherCatId,
        type: RecordType.diary.storageKey,
        occurredAt: fixedNow,
        photoPaths: '["photos/other.jpg"]',
      );

      expect(await records.referencedPhotoPathsForCat(catId), <String>{
        'photos/a.jpg',
        'photos/b.jpg',
      });
    });
  });
}

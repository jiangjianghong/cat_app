import 'dart:typed_data';

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/record_draft.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/photo/photo_store.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/data/services/record_submission_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late CatRepository cats;
  late RecordRepository records;
  late String catId;
  final DateTime now = DateTime(2026, 9, 3, 12);

  setUp(() async {
    db = createTestDatabase();
    cats = CatRepository(db, now: () => now);
    records = RecordRepository(db, now: () => now);
    catId = (await cats.create(name: '咕噜')).id;
  });

  tearDown(() => db.close());

  test('历史芯片按最近使用去重并限制 6 项', () async {
    for (int i = 0; i < 8; i++) {
      await records.add(
        catId: catId,
        type: RecordType.foodChange,
        occurredAt: now.subtract(Duration(days: i)),
        textValue: i.isEven ? '  皇家  ' : '渴望',
      );
    }
    await records.add(
      catId: catId,
      type: RecordType.bath,
      occurredAt: now,
      textValue: '不应出现',
    );

    expect(
      await records.watchRecentTextValues(catId, RecordType.foodChange).first,
      <String>['皇家', '渴望'],
    );
  });

  test('提交映射类型字段、备注和照片路径', () async {
    final MemoryPhotoStore photos = MemoryPhotoStore();
    final RecordSubmissionService service = RecordSubmissionService(records, photos);
    final RecordDraft draft = RecordDraft.initial(
      catId: catId,
      type: RecordType.diary,
      now: now,
    ).copyWith(
      textValue: '今天晒太阳',
      note: '备注',
      extra: <String, Object?>{'mood': 'happy'},
      pendingPhotos: <PendingPhoto>[
        PendingPhoto(sourceName: 'a.jpg', bytes: Uint8List.fromList(<int>[1])),
      ],
    );

    final CatRecord result = await service.submit(draft);

    expect(result.textValue, '今天晒太阳');
    expect(result.extraJson, contains('"mood":"happy"'));
    expect(result.extraJson, contains('"note":"备注"'));
    expect(result.photoPaths, contains('photos/'));
  });

  test('数据库失败时删除本次已写入照片且不留记录', () async {
    final FailingRecordRepository failingRecords = FailingRecordRepository(db);
    final MemoryPhotoStore photos = MemoryPhotoStore();
    final RecordSubmissionService service =
        RecordSubmissionService(failingRecords, photos);
    final RecordDraft draft = RecordDraft.initial(
      catId: catId,
      type: RecordType.diary,
      now: now,
    ).copyWith(
      textValue: '失败测试',
      pendingPhotos: <PendingPhoto>[
        PendingPhoto(sourceName: 'a.jpg', bytes: Uint8List.fromList(<int>[1])),
        PendingPhoto(sourceName: 'b.jpg', bytes: Uint8List.fromList(<int>[2])),
      ],
    );

    await expectLater(service.submit(draft), throwsA(isA<RecordSubmissionException>()));
    expect(photos.deleted, hasLength(2));
    expect(await records.watchAllForCat(catId).first, isEmpty);
  });
}

class MemoryPhotoStore implements PhotoStore {
  final Map<String, Uint8List> files = <String, Uint8List>{};
  final List<String> deleted = <String>[];

  @override
  Future<List<PendingPhoto>> pickGallery({required int maxCount}) async => <PendingPhoto>[];

  @override
  Future<PendingPhoto?> pickCamera() async => null;

  @override
  Future<Uint8List?> readBytes(String relativePath) async => files[relativePath];

  @override
  Future<List<String>> commit(Iterable<PendingPhoto> photos) async {
    final List<String> paths = <String>[];
    for (final PendingPhoto photo in photos) {
      final String path = 'photos/${files.length}-${photo.sourceName}';
      files[path] = photo.bytes;
      paths.add(path);
    }
    return paths;
  }

  @override
  Future<void> delete(String relativePath) async {
    deleted.add(relativePath);
    files.remove(relativePath);
  }

  @override
  Future<void> deleteMany(Iterable<String> relativePaths) async {
    for (final String path in relativePaths) {
      await delete(path);
    }
  }

  @override
  Future<void> cleanOrphans(Set<String> referencedPaths) async {}
}

class FailingRecordRepository extends RecordRepository {
  FailingRecordRepository(super.db);

  @override
  Future<CatRecord> add({
    required String catId,
    required RecordType type,
    required DateTime occurredAt,
    double? numValue,
    String? textValue,
    Map<String, Object?>? extra,
    List<String>? photoPaths,
  }) async {
    throw StateError('database down');
  }
}

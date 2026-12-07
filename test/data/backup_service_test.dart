import 'dart:convert';
import 'dart:typed_data';

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/models/record_presentation.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/photo/photo_store.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/data/seed_service.dart';
import 'package:cat_app/data/services/backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late MemoryPhotoStore photos;
  late BackupService service;
  late CatRepository cats;
  late RecordRepository records;
  final now = DateTime(2026, 11, 30, 12);
  late Uint8List imageBytes;

  setUp(() {
    db = createTestDatabase();
    photos = MemoryPhotoStore();
    service = BackupService(db, photos, now: () => now);
    cats = CatRepository(db, now: () => now);
    records = RecordRepository(db, now: () => now);
    imageBytes = Uint8List.fromList(
      img.encodePng(img.Image(width: 4, height: 3)),
    );
  });

  tearDown(() => db.close());

  Future<Cat> seedCat({String name = '花花', String? avatarPath}) async {
    final cat = await cats.create(
      name: name,
      gender: Gender.female,
      isNeutered: true,
      birthday: DateTime(2020, 1, 2),
      adoptedAt: DateTime(2020, 2, 3),
      themeColorIndex: 2,
      avatarPath: avatarPath,
    );
    if (avatarPath != null) photos.files[avatarPath] = imageBytes;
    return cat;
  }

  Future<String> seedArchive() async {
    final cat = await seedCat(avatarPath: 'photos/avatar.jpg');
    await records.add(
      catId: cat.id,
      type: RecordType.diary,
      occurredAt: DateTime(2026, 11, 28, 16),
      textValue: '晒太阳',
      extra: const {'mood': 'happy', 'note': '窗边'},
      photoPaths: ['photos/diary.jpg'],
    );
    photos.files['photos/diary.jpg'] = imageBytes;
    return service.exportJson();
  }

  test('导出所有存活数据和引用照片，跳过软删除行并可预览', () async {
    await seedArchive();
    final cat = await seedCat(name: '已删除');
    await cats.softDeleteCascade(cat.id);

    final source = await service.exportJson();
    final decoded = jsonDecode(source) as Map<String, dynamic>;
    final preview = service.inspectJson(source);

    expect(decoded['format'], BackupService.format);
    expect(decoded['schemaVersion'], BackupService.schemaVersion);
    expect(decoded['cats'], hasLength(1));
    expect(decoded['records'], hasLength(1));
    expect(decoded['tiles'], hasLength(4));
    expect(decoded['reminder_rules'], isNotEmpty);
    expect(decoded['photos'], hasLength(2));
    expect(preview.catCount, 1);
    expect(preview.recordCount, 1);
    expect(preview.photoCount, 2);
  });

  test('重复导入合并成全新猫，行外键与照片路径全部重映射', () async {
    final source = await seedArchive();
    final originalCat = (await db.select(db.cats).get()).single;
    final originalRecord = (await db.select(db.records).get()).single;

    final first = await service.importJson(source);
    final second = await service.importJson(source);

    expect(first.catIds, hasLength(1));
    expect(second.catIds, hasLength(1));
    expect(first.catIds.single, isNot(originalCat.id));
    expect(second.catIds.single, isNot(first.catIds.single));
    final allCats = await db.select(db.cats).get();
    final allRecords = await db.select(db.records).get();
    final allTiles = await db.select(db.tiles).get();
    final allRules = await db.select(db.reminderRules).get();
    expect(allCats, hasLength(3));
    expect(allRecords, hasLength(3));
    expect(allTiles, hasLength(12));
    expect(allRules.length, greaterThan(0));
    expect(allRecords.map((row) => row.id).toSet(), hasLength(3));

    for (final importedId in [first.catIds.single, second.catIds.single]) {
      final imported = allCats.singleWhere((row) => row.id == importedId);
      expect(imported.name, '花花');
      expect(imported.avatarPath, isNot('photos/avatar.jpg'));
      expect(await photos.readBytes(imported.avatarPath!), isNotNull);
      final importedRecord = allRecords.singleWhere(
        (row) => row.catId == importedId,
      );
      expect(importedRecord.id, isNot(originalRecord.id));
      final paths = (jsonDecode(importedRecord.photoPaths!) as List<dynamic>)
          .cast<String>();
      expect(paths, hasLength(1));
      expect(paths.single, isNot('photos/diary.jpg'));
      expect(await photos.readBytes(paths.single), isNotNull);
      expect(allTiles.where((row) => row.catId == importedId), hasLength(4));
      expect(allRules.where((row) => row.catId == importedId), isNotEmpty);
    }
    expect(originalCat.id, isNot(first.catIds.single));
    expect(
      photos.files.keys,
      containsAll(['photos/avatar.jpg', 'photos/diary.jpg']),
    );
  });

  test('DB 事务失败会回滚新增行并尽力清除刚提交的照片', () async {
    final source = await seedArchive();
    final beforeCats = await db.select(db.cats).get();
    final beforeRecords = await db.select(db.records).get();
    final beforeTiles = await db.select(db.tiles).get();
    final beforeRules = await db.select(db.reminderRules).get();
    await db.customStatement('''
      CREATE TRIGGER fail_backup_tile BEFORE INSERT ON tiles
      BEGIN SELECT RAISE(ABORT, 'forced backup failure'); END
    ''');

    await expectLater(
      service.importJson(source),
      throwsA(isA<BackupException>()),
    );

    expect(await db.select(db.cats).get(), beforeCats);
    expect(await db.select(db.records).get(), beforeRecords);
    expect(await db.select(db.tiles).get(), beforeTiles);
    expect(await db.select(db.reminderRules).get(), beforeRules);
    expect(
      photos.files.keys,
      containsAll(['photos/avatar.jpg', 'photos/diary.jpg']),
    );
    expect(photos.deleted, hasLength(2));
    expect(photos.deleted, isNot(contains('photos/avatar.jpg')));
  });

  test('部分照片提交失败会补偿已提交照片并保留原始错误', () async {
    final source = await seedArchive();
    final beforeCats = await db.select(db.cats).get();
    final beforeRecords = await db.select(db.records).get();
    final failure = StateError('forced photo commit failure');
    photos.failOnCommitCall = 2;
    photos.commitFailure = failure;

    await expectLater(
      service.importJson(source),
      throwsA(
        isA<BackupException>().having((e) => e.cause, 'cause', same(failure)),
      ),
    );

    expect(await db.select(db.cats).get(), beforeCats);
    expect(await db.select(db.records).get(), beforeRecords);
    expect(photos.deleted, ['photos/import-0.jpg']);
    expect(photos.files.keys.toSet(), {
      'photos/avatar.jpg',
      'photos/diary.jpg',
    });
  });

  test('补偿删除某张照片失败仍继续清理其他照片且不掩盖 DB 错误', () async {
    final source = await seedArchive();
    final beforeCats = await db.select(db.cats).get();
    photos.failDeletePaths.add('photos/import-0.jpg');
    await db.customStatement('''
      CREATE TRIGGER fail_backup_cat BEFORE INSERT ON cats
      BEGIN SELECT RAISE(ABORT, 'forced backup failure'); END
    ''');

    await expectLater(
      service.importJson(source),
      throwsA(
        isA<BackupException>().having(
          (e) => e.cause.toString(),
          'cause',
          contains('forced backup failure'),
        ),
      ),
    );

    expect(await db.select(db.cats).get(), beforeCats);
    expect(photos.deleted, ['photos/import-0.jpg', 'photos/import-1.jpg']);
    expect(photos.files, contains('photos/import-0.jpg'));
    expect(photos.files, isNot(contains('photos/import-1.jpg')));
    expect(
      photos.files.keys,
      containsAll(['photos/avatar.jpg', 'photos/diary.jpg']),
    );
  });

  test('纯文字日记可以不选心情并完整往返', () async {
    final cat = await seedCat();
    await records.add(
      catId: cat.id,
      type: RecordType.diary,
      occurredAt: now,
      textValue: '今天在窗边睡了一下午',
    );

    final source = await service.exportJson();
    expect(service.inspectJson(source).recordCount, 1);
    final result = await service.importJson(source);
    final allRecords = await db.select(db.records).get();
    final imported = allRecords.singleWhere(
      (row) => row.catId == result.catIds.single,
    );
    expect(imported.textValue, '今天在窗边睡了一下午');
    expect(imported.extraJson, isNull);
  });

  test('升级保留的 SeedService 数据和新记录能一起完整备份往返', () async {
    await SeedService(cats, records).seedIfEmpty();
    final migrationNow = DateTime.now();
    final upgradedService = BackupService(db, photos, now: () => migrationNow);
    final originalCats = await db.select(db.cats).get();
    await records.add(
      catId: originalCats.first.id,
      type: RecordType.vaccine,
      occurredAt: migrationNow.subtract(const Duration(hours: 1)),
      extra: const <String, Object?>{
        'vaccineKind': 'rabies',
        'note': '升级后新增的真实记录',
        'clinic': <String, Object?>{'name': '爱宠医院', 'batch': 'R2026'},
      },
    );
    final originalRecords = await db.select(db.records).get();
    final legacyVaccine = originalRecords.singleWhere(
      (record) => record.extraJson == '{"kind":"猫三联"}',
    );

    final source = await upgradedService.exportJson();
    expect(
      upgradedService.inspectJson(source).recordCount,
      originalRecords.length,
    );
    final result = await upgradedService.importJson(source);
    final importedCatIds = result.catIds.toSet();
    final allRecords = await db.select(db.records).get();
    final importedRecords = allRecords
        .where((record) => importedCatIds.contains(record.catId))
        .toList();

    expect(result.catIds, hasLength(originalCats.length));
    expect(await db.select(db.cats).get(), hasLength(originalCats.length * 2));
    expect(allRecords, hasLength(originalRecords.length * 2));
    expect(_recordPayloads(importedRecords), _recordPayloads(originalRecords));
    expect(
      importedRecords
          .singleWhere((record) => record.extraJson == legacyVaccine.extraJson)
          .id,
      isNot(legacyVaccine.id),
    );
    expect(
      (await db.select(db.records).get()).singleWhere(
        (record) => record.id == legacyVaccine.id,
      ),
      legacyVaccine,
    );
  });

  test('未知旧选项和扩展 JSON 字段按原样往返并继续使用详情容错', () async {
    final cat = await seedCat();
    final payloads = <RecordType, Map<String, Object?>>{
      RecordType.vaccine: <String, Object?>{
        'vaccineKind': 'legacy-vaccine',
        'kind': '旧版疫苗名称',
        'extension': <String, Object?>{
          'source': 'old',
          'values': <Object?>[1, true, null],
        },
      },
      RecordType.anomaly: <String, Object?>{'anomalyKind': 'legacy-anomaly'},
      RecordType.diary: <String, Object?>{'mood': 'legacy-mood', 'note': 42},
    };
    for (final payload in payloads.entries) {
      await records.add(
        catId: cat.id,
        type: payload.key,
        occurredAt: now,
        extra: payload.value,
      );
    }
    final originalRecords = await db.select(db.records).get();

    final source = await service.exportJson();
    final result = await service.importJson(source);
    final importedRecords = (await db.select(db.records).get())
        .where((record) => record.catId == result.catIds.single)
        .toList();

    expect(_recordPayloads(importedRecords), _recordPayloads(originalRecords));
    final summaries = <String, String>{
      for (final record in importedRecords)
        record.type: RecordPresentation.fromRecord(record)!.primarySummary,
    };
    expect(summaries, <String, String>{
      'vaccine': '其他',
      'anomaly': '未分类',
      'diary': '未标记',
    });
  });

  test('空档案也能导出、预览并导入且不创建数据', () async {
    final source = await service.exportJson();
    final summary = service.inspectJson(source);
    final result = await service.importJson(source);

    expect(summary.catCount, 0);
    expect(summary.recordCount, 0);
    expect(summary.tileCount, 0);
    expect(summary.reminderRuleCount, 0);
    expect(summary.photoCount, 0);
    expect(summary.totalPhotoBytes, 0);
    expect(result.catIds, isEmpty);
    expect(await db.select(db.cats).get(), isEmpty);
    expect(photos.commitCalls, 0);
  });

  test('坏 JSON、未知新版本、超限和缺失照片均返回可读错误', () async {
    await expectLater(
      Future.sync(() => service.inspectJson('{bad json')),
      throwsA(
        isA<BackupException>().having(
          (e) => e.message,
          'message',
          contains('损坏'),
        ),
      ),
    );
    final source = await seedArchive();
    final futureVersion = _mutableArchive(source)..['schemaVersion'] = 2;
    expect(
      () => service.inspectJson(jsonEncode(futureVersion)),
      throwsA(
        isA<BackupException>().having(
          (e) => e.message,
          'message',
          contains('较新版本'),
        ),
      ),
    );
    final limited = BackupService(
      db,
      photos,
      now: () => now,
      limits: const BackupLimits(maxCats: 0),
    );
    expect(
      () => limited.inspectJson(source),
      throwsA(
        isA<BackupException>().having(
          (e) => e.message,
          'message',
          contains('猫咪数量'),
        ),
      ),
    );
    final missingPhoto = _mutableArchive(source)..['photos'] = <Object?>[];
    expect(
      () => service.inspectJson(jsonEncode(missingPhoto)),
      throwsA(
        isA<BackupException>().having(
          (e) => e.message,
          'message',
          contains('缺少引用的照片'),
        ),
      ),
    );
    final tooLarge = BackupService(
      db,
      photos,
      now: () => now,
      limits: const BackupLimits(maxArchiveBytes: 16),
    );
    expect(
      () => tooLarge.inspectJson(source),
      throwsA(
        isA<BackupException>().having(
          (e) => e.message,
          'message',
          contains('大小上限'),
        ),
      ),
    );

    final limits = <BackupLimits>[
      const BackupLimits(maxRows: 1),
      const BackupLimits(maxPhotos: 1),
      const BackupLimits(maxPhotoBytes: 1),
      const BackupLimits(maxTotalPhotoBytes: 1),
      const BackupLimits(maxPhotoPixels: 11),
    ];
    for (final limit in limits) {
      final bounded = BackupService(db, photos, now: () => now, limits: limit);
      expect(
        () => bounded.inspectJson(source),
        throwsA(isA<BackupException>()),
      );
    }
  });

  test('校验未知类型、失效关系、重复 ID 和不安全照片路径', () async {
    final source = await seedArchive();
    final unknownType = _mutableArchive(source);
    (unknownType['records'] as List<dynamic>).single['type'] = 'futureType';
    expect(
      () => service.inspectJson(jsonEncode(unknownType)),
      throwsA(isA<BackupException>()),
    );

    final unknownCat = _mutableArchive(source);
    (unknownCat['records'] as List<dynamic>).single['catId'] = 'missing-cat';
    expect(
      () => service.inspectJson(jsonEncode(unknownCat)),
      throwsA(
        isA<BackupException>().having(
          (e) => e.message,
          'message',
          contains('关联不到猫咪'),
        ),
      ),
    );

    final duplicateId = _mutableArchive(source);
    final catId = (duplicateId['cats'] as List<dynamic>).single['id'];
    (duplicateId['records'] as List<dynamic>).single['id'] = catId;
    expect(
      () => service.inspectJson(jsonEncode(duplicateId)),
      throwsA(
        isA<BackupException>().having(
          (e) => e.message,
          'message',
          contains('重复'),
        ),
      ),
    );

    final unsafePath = _mutableArchive(source);
    (unsafePath['cats'] as List<dynamic>).single['avatarPath'] =
        'photos/../private.jpg';
    expect(
      () => service.inspectJson(jsonEncode(unsafePath)),
      throwsA(
        isA<BackupException>().having(
          (e) => e.message,
          'message',
          contains('逻辑路径'),
        ),
      ),
    );

    final invalidEnum = _mutableArchive(source);
    (invalidEnum['cats'] as List<dynamic>).single['gender'] = 'futureGender';
    expect(
      () => service.inspectJson(jsonEncode(invalidEnum)),
      throwsA(isA<BackupException>()),
    );

    final invalidRule = _mutableArchive(source);
    (invalidRule['reminder_rules'] as List<dynamic>).first['intervalDays'] = 0;
    expect(
      () => service.inspectJson(jsonEncode(invalidRule)),
      throwsA(
        isA<BackupException>().having(
          (e) => e.message,
          'message',
          contains('周期'),
        ),
      ),
    );
  });

  test('导出发现引用照片缺失时显式失败，不返回不完整备份', () async {
    await seedArchive();
    photos.files.remove('photos/diary.jpg');
    await expectLater(
      service.exportJson(),
      throwsA(
        isA<BackupException>().having(
          (e) => e.message,
          'message',
          contains('缺少照片'),
        ),
      ),
    );
  });

  test('拒绝损坏附加信息、重复关系和未来记录，同时允许超过 8 格磁贴备份', () async {
    final source = await seedArchive();
    final invalidArchives = <Map<String, dynamic>>[];
    void invalid(void Function(Map<String, dynamic>) mutate) {
      final archive = _mutableArchive(source);
      mutate(archive);
      invalidArchives.add(archive);
    }

    invalid((archive) {
      (archive['records'] as List<dynamic>).single['extraJson'] = '{"mood":';
    });
    invalid((archive) {
      (archive['records'] as List<dynamic>).single['extraJson'] = '[]';
    });
    invalid((archive) {
      (archive['records'] as List<dynamic>).single['photoPaths'] = jsonEncode(
        List<String>.filled(7, 'photos/diary.jpg'),
      );
    });
    invalid((archive) {
      (archive['records'] as List<dynamic>).single['occurredAt'] = now
          .add(const Duration(seconds: 1))
          .millisecondsSinceEpoch;
    });
    invalid((archive) {
      final rules = archive['reminder_rules'] as List<dynamic>;
      rules.add(
        Map<String, dynamic>.from(rules.first as Map<String, dynamic>)
          ..['id'] = 'duplicate-rule',
      );
    });
    invalid((archive) {
      final tiles = archive['tiles'] as List<dynamic>;
      tiles.add(
        Map<String, dynamic>.from(tiles.first as Map<String, dynamic>)
          ..['id'] = 'duplicate-tile'
          ..['sortOrder'] = 10,
      );
    });

    for (final archive in invalidArchives) {
      expect(
        () => service.inspectJson(jsonEncode(archive)),
        throwsA(isA<BackupException>()),
      );
    }

    // 超过 8 格磁贴（例如 5 块宽磁贴 = 10 格）应允许正常校验导入
    final manyTilesArchive = _mutableArchive(source);
    final manyTiles = manyTilesArchive['tiles'] as List<dynamic>;
    for (final tile in manyTiles) {
      (tile as Map<String, dynamic>)['size'] = 'wide';
    }
    manyTiles.add(
      Map<String, dynamic>.from(manyTiles.first as Map<String, dynamic>)
        ..['id'] = 'extra-wide-tile'
        ..['recordType'] = 'temperature'
        ..['sortOrder'] = 10,
    );
    final summary = service.inspectJson(jsonEncode(manyTilesArchive));
    expect(summary.tileCount, manyTiles.length);
    expect(photos.commitCalls, 0);
  });

  test('照片编码、图片内容和重复照片在写入之前均被拒绝', () async {
    final source = await seedArchive();
    final badEncoding = _mutableArchive(source);
    (badEncoding['photos'] as List<dynamic>).first['base64'] = 'not base64';
    final badImage = _mutableArchive(source);
    (badImage['photos'] as List<dynamic>).first['base64'] = base64Encode([
      1,
      2,
      3,
      4,
    ]);
    final duplicatePhoto = _mutableArchive(source);
    final photoRows = duplicatePhoto['photos'] as List<dynamic>;
    photoRows.add(
      Map<String, dynamic>.from(photoRows.first as Map<String, dynamic>),
    );

    for (final archive in [badEncoding, badImage, duplicatePhoto]) {
      await expectLater(
        service.importJson(jsonEncode(archive)),
        throwsA(isA<BackupException>()),
      );
    }

    expect(photos.commitCalls, 0);
    expect(await db.select(db.cats).get(), hasLength(1));
    expect(photos.files.keys.toSet(), {
      'photos/avatar.jpg',
      'photos/diary.jpg',
    });
  });
}

Map<String, dynamic> _mutableArchive(String source) =>
    jsonDecode(source) as Map<String, dynamic>;

List<String> _recordPayloads(List<CatRecord> records) => records.map((record) {
  final payload = record.toJson()
    ..remove('id')
    ..remove('catId');
  return jsonEncode(payload);
}).toList()..sort();

class MemoryPhotoStore implements PhotoStore {
  final Map<String, Uint8List> files = <String, Uint8List>{};
  final List<String> deleted = <String>[];
  final Set<String> failDeletePaths = <String>{};
  int commitCalls = 0;
  int? failOnCommitCall;
  Object? commitFailure;
  int _next = 0;

  @override
  Future<Uint8List?> readBytes(String relativePath) async =>
      files[relativePath];

  @override
  Future<List<String>> commit(Iterable<PendingPhoto> photos) async {
    commitCalls++;
    if (commitCalls == failOnCommitCall) {
      throw (commitFailure ?? StateError('forced photo commit failure'));
    }
    final paths = <String>[];
    for (final photo in photos) {
      String path;
      do {
        path = 'photos/import-${_next++}.jpg';
      } while (files.containsKey(path));
      files[path] = Uint8List.fromList(photo.bytes);
      paths.add(path);
    }
    return paths;
  }

  @override
  Future<void> delete(String relativePath) async {
    deleted.add(relativePath);
    if (failDeletePaths.contains(relativePath)) {
      throw StateError('forced photo delete failure');
    }
    files.remove(relativePath);
  }

  @override
  Future<void> deleteMany(Iterable<String> relativePaths) async {
    for (final path in relativePaths) {
      await delete(path);
    }
  }

  @override
  Future<List<PendingPhoto>> pickGallery({required int maxCount}) async => [];

  @override
  Future<PendingPhoto?> pickCamera() async => null;

  @override
  Future<void> cleanOrphans(Set<String> referencedPaths) async {
    files.removeWhere((path, _) => !referencedPaths.contains(path));
  }
}

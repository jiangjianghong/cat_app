import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/cat_draft.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/photo/photo_store.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/data/services/cat_profile_service.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late ControlledCatRepository cats;
  late RecordRepository records;
  late FakePhotoStore photos;
  late CatProfileService service;
  final DateTime today = DateTime(2026, 9, 8, 12);
  final Uint8List bytes = Uint8List.fromList(<int>[1, 2, 3]);
  final PendingPhoto avatar = PendingPhoto(
    sourceName: 'avatar.jpg',
    bytes: bytes,
  );

  setUp(() {
    db = createTestDatabase();
    cats = ControlledCatRepository(db, now: () => today);
    records = RecordRepository(db, now: () => today);
    photos = FakePhotoStore();
    service = CatProfileService(cats, records, photos);
  });

  tearDown(() => db.close());

  test('创建规范化完整资料、头像和默认配置', () async {
    final CatDraft draft = CatDraft.empty().copyWith(
      name: '  咕噜  ',
      gender: Gender.female,
      breed: '  中华田园猫  ',
      isNeutered: true,
      themeColorIndex: 5,
      birthday: DateTime(2024, 1, 1, 15),
      adoptedAt: DateTime(2024, 2, 1, 10),
      avatarChange: ReplaceCatAvatar(avatar),
    );

    final Cat cat = await service.create(draft, today: today);

    expect(cat.name, '咕噜');
    expect(cat.breed, '中华田园猫');
    expect(cat.gender, Gender.female);
    expect(cat.isNeutered, isTrue);
    expect(cat.themeColorIndex, 5);
    expect(cat.birthday, DateTime(2024, 1, 1).millisecondsSinceEpoch);
    expect(cat.adoptedAt, DateTime(2024, 2, 1).millisecondsSinceEpoch);
    expect(cat.avatarPath, 'photos/new.jpg');
    expect(photos.commits.single, <PendingPhoto>[avatar]);
    expect(photos.files.keys, contains('photos/new.jpg'));
    expect(photos.deleted, isEmpty);
    expect(await db.select(db.tiles).get(), hasLength(4));
    expect(await db.select(db.reminderRules).get(), isNotEmpty);
  });

  test('无头像创建和移除态创建均不写入文件', () async {
    for (final CatAvatarChange change in <CatAvatarChange>[
      const KeepCatAvatar(),
      const RemoveCatAvatar(),
    ]) {
      final Cat cat = await service.create(
        CatDraft.empty().copyWith(name: '咕噜', avatarChange: change),
        today: today,
      );
      expect(cat.avatarPath, isNull);
    }
    expect(photos.commits, isEmpty);
  });

  test('校验失败先于文件提交和数据库写入', () async {
    final CatDraft draft = CatDraft.empty().copyWith(
      name: '   ',
      avatarChange: ReplaceCatAvatar(avatar),
    );

    await expectLater(
      service.create(draft, today: today),
      throwsA(
        isA<CatProfileException>().having(
          (CatProfileException error) => error.cause,
          'cause',
          isA<ArgumentError>(),
        ),
      ),
    );
    expect(photos.commits, isEmpty);
    expect(await cats.watchAll().first, isEmpty);
  });

  test('创建数据库失败时删除新头像，保留原异常', () async {
    cats.failCreate = true;
    final CatDraft draft = CatDraft.empty().copyWith(
      name: '咕噜',
      avatarChange: ReplaceCatAvatar(avatar),
    );

    await expectLater(
      service.create(draft, today: today),
      throwsA(
        isA<CatProfileException>().having(
          (CatProfileException error) => error.cause,
          'cause',
          same(cats.failure),
        ),
      ),
    );
    expect(photos.deleted, <String>['photos/new.jpg']);
    expect(photos.files, isEmpty);
    expect(await cats.watchAll().first, isEmpty);
  });

  test('头像提交失败时不更新数据库或删除旧头像', () async {
    final Cat cat = await cats.create(name: '咕噜', avatarPath: 'photos/old.jpg');
    photos.files['photos/old.jpg'] = bytes;
    photos.commitFailure = StateError('photo write failed');

    await expectLater(
      service.update(
        cat.id,
        CatDraft.fromCat(
          cat,
        ).copyWith(name: '不应写入', avatarChange: ReplaceCatAvatar(avatar)),
        today: today,
      ),
      throwsA(
        isA<CatProfileException>().having(
          (CatProfileException error) => error.cause,
          'cause',
          same(photos.commitFailure),
        ),
      ),
    );
    expect((await cats.getById(cat.id))?.name, '咕噜');
    expect((await cats.getById(cat.id))?.avatarPath, 'photos/old.jpg');
    expect(photos.deleted, isEmpty);
    expect(photos.files.keys, contains('photos/old.jpg'));
  });

  test('更新数据库失败时删除新头像，旧资料与旧头像保持有效', () async {
    final Cat cat = await cats.create(name: '咕噜', avatarPath: 'photos/old.jpg');
    photos.files['photos/old.jpg'] = bytes;
    cats.failUpdate = true;

    await expectLater(
      service.update(
        cat.id,
        CatDraft.fromCat(
          cat,
        ).copyWith(name: '不应写入', avatarChange: ReplaceCatAvatar(avatar)),
        today: today,
      ),
      throwsA(isA<CatProfileException>()),
    );
    expect(photos.deleted, <String>['photos/new.jpg']);
    expect(photos.files.keys, <String>['photos/old.jpg']);
    expect((await cats.getById(cat.id))?.name, '咕噜');
    expect((await cats.getById(cat.id))?.avatarPath, 'photos/old.jpg');
  });

  test('补偿删除失败不掩盖原数据库异常', () async {
    cats.failCreate = true;
    photos.failDeletes.add('photos/new.jpg');

    await expectLater(
      service.create(
        CatDraft.empty().copyWith(
          name: '咕噜',
          avatarChange: ReplaceCatAvatar(avatar),
        ),
        today: today,
      ),
      throwsA(
        isA<CatProfileException>().having(
          (CatProfileException error) => error.cause,
          'cause',
          same(cats.failure),
        ),
      ),
    );
    expect(photos.deleted, <String>['photos/new.jpg']);
    expect(await cats.watchAll().first, isEmpty);
  });

  test('保留头像不提交或删除文件，但更新规范化资料', () async {
    final Cat cat = await cats.create(name: '咕噜', avatarPath: 'photos/old.jpg');
    photos.files['photos/old.jpg'] = bytes;

    final Cat updated = await service.update(
      cat.id,
      CatDraft.fromCat(cat).copyWith(name: '  黑炭  ', breed: '   '),
      today: today,
    );

    expect(updated.name, '黑炭');
    expect(updated.breed, isNull);
    expect(updated.avatarPath, 'photos/old.jpg');
    expect(photos.commits, isEmpty);
    expect(photos.deleted, isEmpty);
  });

  test('替换成功后才删除旧头像，且文件清理失败不改变保存结果', () async {
    final Cat cat = await cats.create(name: '咕噜', avatarPath: 'photos/old.jpg');
    photos.files['photos/old.jpg'] = bytes;
    photos.failDeletes.add('photos/old.jpg');
    photos.beforeDelete = (String path) async {
      expect((await cats.getById(cat.id))?.avatarPath, 'photos/new.jpg');
    };

    final Cat updated = await service.update(
      cat.id,
      CatDraft.fromCat(cat).copyWith(avatarChange: ReplaceCatAvatar(avatar)),
      today: today,
    );

    expect(updated.avatarPath, 'photos/new.jpg');
    expect(photos.deleted, <String>['photos/old.jpg']);
    expect(photos.files.keys, contains('photos/new.jpg'));
  });

  test('移除头像成功后删除旧文件，移除失败保留旧文件', () async {
    final Cat cat = await cats.create(name: '咕噜', avatarPath: 'photos/old.jpg');
    photos.files['photos/old.jpg'] = bytes;
    final CatDraft draft = CatDraft.fromCat(
      cat,
    ).copyWith(avatarChange: const RemoveCatAvatar());
    cats.failUpdate = true;

    await expectLater(
      service.update(cat.id, draft, today: today),
      throwsA(isA<CatProfileException>()),
    );
    expect(photos.deleted, isEmpty);
    expect(photos.files.keys, contains('photos/old.jpg'));
    cats.failUpdate = false;
    photos.beforeDelete = (String path) async {
      expect((await cats.getById(cat.id))?.avatarPath, isNull);
    };

    final Cat updated = await service.update(cat.id, draft, today: today);
    expect(updated.avatarPath, isNull);
    expect(photos.commits, isEmpty);
    expect(photos.deleted, <String>['photos/old.jpg']);
  });

  test('更新缺失或已删除猫先失败，不提交新头像', () async {
    final Cat cat = await cats.create(name: '咕噜');
    await cats.softDeleteCascade(cat.id);
    for (final String id in <String>['missing', cat.id]) {
      await expectLater(
        service.update(
          id,
          CatDraft.empty().copyWith(
            name: '不应保存',
            avatarChange: ReplaceCatAvatar(avatar),
          ),
          today: today,
        ),
        throwsA(
          isA<CatProfileException>().having(
            (CatProfileException error) => error.cause,
            'cause',
            isA<CatNotFoundException>(),
          ),
        ),
      );
    }
    expect(photos.commits, isEmpty);
  });

  test('提交头像必须返回一个路径，异常结果会补偿且不创建猫', () async {
    photos.nextPaths = <String>['photos/new.jpg', 'photos/unexpected.jpg'];
    await expectLater(
      service.create(
        CatDraft.empty().copyWith(
          name: '咕噜',
          avatarChange: ReplaceCatAvatar(avatar),
        ),
        today: today,
      ),
      throwsA(isA<CatProfileException>()),
    );
    expect(photos.deleted, containsAll(photos.nextPaths));
    expect(photos.files, isEmpty);
    expect(await cats.watchAll().first, isEmpty);
  });

  test('删除先提交四表，再逐路径清理；一个失败仍继续', () async {
    final Cat cat = await cats.create(name: '咕噜', avatarPath: 'photos/old.jpg');
    await records.add(
      catId: cat.id,
      type: RecordType.diary,
      occurredAt: today,
      photoPaths: <String>['photos/record-a.jpg', 'photos/record-b.jpg'],
    );
    for (final String path in <String>[
      'photos/old.jpg',
      'photos/record-a.jpg',
      'photos/record-b.jpg',
    ]) {
      photos.files[path] = bytes;
    }
    photos.failDeletes.add('photos/old.jpg');
    photos.beforeDelete = (String path) async {
      expect(await cats.getById(cat.id), isNull);
      expect(await records.watchTimeline(cat.id).first, isEmpty);
    };
    expect((await service.deletionPreview(cat.id)).recordCount, 1);

    final DeletedCatData deleted = await service.delete(cat.id);

    expect(deleted.recordCount, 1);
    expect(photos.deleted.toSet(), deleted.photoPaths);
    expect(photos.files.keys, <String>['photos/old.jpg']);
    expect(
      (await db.select(db.tiles).get()).every((Tile t) => t.deletedAt != null),
      isTrue,
    );
    expect(
      (await db.select(db.reminderRules).get()).every(
        (ReminderRule r) => r.deletedAt != null,
      ),
      isTrue,
    );
  });

  test('级联事务失败时不删除任何文件，所有数据保持有效', () async {
    final Cat cat = await cats.create(name: '咕噜', avatarPath: 'photos/old.jpg');
    await records.add(
      catId: cat.id,
      type: RecordType.diary,
      occurredAt: today,
      photoPaths: <String>['photos/record.jpg'],
    );
    photos.files['photos/old.jpg'] = bytes;
    photos.files['photos/record.jpg'] = bytes;
    await db.customStatement('''
      CREATE TRIGGER fail_tile_delete BEFORE UPDATE OF deleted_at ON tiles
      BEGIN SELECT RAISE(ABORT, 'forced failure'); END
    ''');

    await expectLater(
      service.delete(cat.id),
      throwsA(isA<CatProfileException>()),
    );

    expect(photos.deleted, isEmpty);
    expect(photos.files, hasLength(2));
    expect(await cats.getById(cat.id), isNotNull);
    expect(await records.watchTimeline(cat.id).first, hasLength(1));
    expect(
      (await db.select(db.tiles).get()).every((Tile t) => t.deletedAt == null),
      isTrue,
    );
    expect(
      (await db.select(db.reminderRules).get()).every(
        (ReminderRule r) => r.deletedAt == null,
      ),
      isTrue,
    );
  });

  test('孤儿清理合并有效头像和照片，忽略删除行及损坏 JSON', () async {
    final Cat cat = await cats.create(
      name: '咕噜',
      avatarPath: 'photos/avatar.jpg',
    );
    final Cat removed = await cats.create(
      name: '黑炭',
      avatarPath: 'photos/deleted-avatar.jpg',
    );
    await records.add(
      catId: cat.id,
      type: RecordType.diary,
      occurredAt: today,
      photoPaths: <String>['photos/record.jpg'],
    );
    final CatRecord deletedRecord = await records.add(
      catId: cat.id,
      type: RecordType.diary,
      occurredAt: today,
      photoPaths: <String>['photos/deleted-record.jpg'],
    );
    await records.softDelete(deletedRecord.id);
    await cats.softDeleteCascade(removed.id);
    await db
        .into(db.records)
        .insert(
          RecordsCompanion.insert(
            id: 'broken',
            catId: cat.id,
            type: 'diary',
            occurredAt: 0,
            photoPaths: const Value<String?>('{broken'),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    for (final String path in <String>[
      'photos/avatar.jpg',
      'photos/record.jpg',
      'photos/deleted-avatar.jpg',
      'photos/deleted-record.jpg',
      'photos/orphan.jpg',
    ]) {
      photos.files[path] = bytes;
    }

    await service.cleanOrphans();

    expect(photos.cleanedReferences, <String>{
      'photos/avatar.jpg',
      'photos/record.jpg',
    });
    expect(photos.files.keys.toSet(), photos.cleanedReferences);
  });
}

class ControlledCatRepository extends CatRepository {
  ControlledCatRepository(super.db, {required super.now});

  final StateError failure = StateError('database write failed');
  bool failCreate = false;
  bool failUpdate = false;

  @override
  Future<Cat> create({
    required String name,
    int themeColorIndex = 0,
    DateTime? birthday,
    Gender gender = Gender.unknown,
    String? breed,
    bool isNeutered = false,
    DateTime? adoptedAt,
    String? avatarPath,
    Map<String, int>? defaultIntervals,
  }) {
    if (failCreate) return Future<Cat>.error(failure);
    return super.create(
      name: name,
      themeColorIndex: themeColorIndex,
      birthday: birthday,
      gender: gender,
      breed: breed,
      isNeutered: isNeutered,
      adoptedAt: adoptedAt,
      avatarPath: avatarPath,
      defaultIntervals: defaultIntervals,
    );
  }

  @override
  Future<Cat> update({
    required String id,
    required String name,
    required Gender gender,
    required bool isNeutered,
    required int themeColorIndex,
    required String? avatarPath,
    bool updateAvatar = true,
    DateTime? birthday,
    String? breed,
    DateTime? adoptedAt,
  }) {
    if (failUpdate) return Future<Cat>.error(failure);
    return super.update(
      id: id,
      name: name,
      gender: gender,
      isNeutered: isNeutered,
      themeColorIndex: themeColorIndex,
      avatarPath: avatarPath,
      updateAvatar: updateAvatar,
      birthday: birthday,
      breed: breed,
      adoptedAt: adoptedAt,
    );
  }
}

class FakePhotoStore implements PhotoStore {
  final Map<String, Uint8List> files = <String, Uint8List>{};
  final List<List<PendingPhoto>> commits = <List<PendingPhoto>>[];
  final List<String> deleted = <String>[];
  final Set<String> failDeletes = <String>{};
  List<String> nextPaths = <String>['photos/new.jpg'];
  Set<String>? cleanedReferences;
  Object? commitFailure;
  Future<void> Function(String path)? beforeDelete;

  @override
  Future<List<PendingPhoto>> pickGallery({required int maxCount}) async =>
      <PendingPhoto>[];

  @override
  Future<PendingPhoto?> pickCamera() async => null;

  @override
  Future<Uint8List?> readBytes(String relativePath) async =>
      files[relativePath];

  @override
  Future<List<String>> commit(Iterable<PendingPhoto> photos) async {
    final List<PendingPhoto> pending = photos.toList();
    commits.add(pending);
    if (commitFailure != null) throw commitFailure!;
    for (final String path in nextPaths) {
      files[path] = pending.first.bytes;
    }
    return List<String>.of(nextPaths);
  }

  @override
  Future<void> delete(String relativePath) async {
    deleted.add(relativePath);
    await beforeDelete?.call(relativePath);
    if (failDeletes.contains(relativePath)) throw StateError('delete failed');
    files.remove(relativePath);
  }

  @override
  Future<void> deleteMany(Iterable<String> relativePaths) async {
    for (final String path in relativePaths) {
      await delete(path);
    }
  }

  @override
  Future<void> cleanOrphans(Set<String> referencedPaths) async {
    cleanedReferences = Set<String>.of(referencedPaths);
    files.removeWhere(
      (String path, Uint8List bytes) => !referencedPaths.contains(path),
    );
  }
}

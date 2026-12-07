import 'package:cat_app/data/cloud/cloud_models.dart';
import 'package:cat_app/data/cloud/sync_engine.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/photo/pending_photo.dart';
import 'package:cat_app/data/photo/photo_store_api.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/data/repositories/reminder_repository.dart';
import 'package:cat_app/data/repositories/tile_repository.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_cloud_gateway.dart';
import '../helpers/test_db.dart';

class _MemoryPhotoStore implements PhotoStore {
  final Map<String, Uint8List> files = <String, Uint8List>{};
  final List<String> deletedPaths = <String>[];
  int _seq = 0;

  @override
  Future<void> cleanOrphans(Set<String> referencedPaths) async {}

  @override
  Future<List<String>> commit(Iterable<PendingPhoto> photos) async {
    final List<String> paths = <String>[];
    for (final PendingPhoto photo in photos) {
      final String path = 'photos/committed-${++_seq}.jpg';
      files[path] = Uint8List.fromList(photo.bytes);
      paths.add(path);
    }
    return paths;
  }

  @override
  Future<void> delete(String relativePath) async {
    files.remove(relativePath);
    deletedPaths.add(relativePath);
  }

  @override
  Future<void> deleteMany(Iterable<String> relativePaths) async {
    for (final String path in relativePaths) {
      files.remove(path);
    }
    deletedPaths.addAll(relativePaths);
  }

  @override
  Future<PendingPhoto?> pickCamera() async => null;

  @override
  Future<List<PendingPhoto>> pickGallery({required int maxCount}) async =>
      <PendingPhoto>[];

  @override
  Future<Uint8List?> readBytes(String relativePath) async =>
      files[relativePath];
}

void main() {
  late AppDatabase db;
  late FakeCloudGateway gateway;
  late _MemoryPhotoStore photos;
  late SyncEngine engine;

  setUp(() {
    db = createTestDatabase();
    gateway = FakeCloudGateway();
    photos = _MemoryPhotoStore();
    engine = SyncEngine(db: db, gateway: gateway, photos: photos);
  });

  tearDown(() async {
    await engine.dispose();
    await gateway.close();
    await db.close();
  });

  test('远端更新猫咪与记录时严格保留本机照片与排序，且不生成破图路径', () async {
    final CatRepository catRepo = CatRepository(db);
    final RecordRepository recRepo = RecordRepository(db);

    final Cat localCat = await catRepo.create(
      name: '橘座',
      avatarPath: 'photos/local-avatar.jpg',
    );
    final CatRecord localRec = await recRepo.add(
      catId: localCat.id,
      type: RecordType.diary,
      occurredAt: DateTime(2026, 12, 7, 10),
      textValue: '旧日记',
      photoPaths: <String>['photos/local-diary-1.jpg'],
    );

    // 模拟另一个共同管理员在云端更新了猫咪名字与日记正文（云端不含照片字段）
    gateway.remoteCats[localCat.id] = RemoteCatRow(
      id: localCat.id,
      shareCode: 'CAT-A7K9M2P4',
      ownerId: 'user-a',
      myRole: CatRole.owner,
      name: '大橘座',
      birthday: localCat.birthday,
      gender: 'male',
      breed: '橘猫',
      isNeutered: true,
      adoptedAt: localCat.adoptedAt,
      themeColorIndex: 2,
      createdAt: localCat.createdAt,
      updatedAt: localCat.updatedAt + 5000,
      deletedAt: null,
    );
    gateway.remoteRecords[localRec.id] = RemoteRecordRow(
      id: localRec.id,
      catId: localCat.id,
      type: RecordType.diary.storageKey,
      occurredAt: localRec.occurredAt,
      numValue: null,
      textValue: '家人修改后的日记',
      extraJson: null,
      createdBy: 'user-b',
      createdAt: localRec.createdAt,
      updatedAt: localRec.updatedAt + 5000,
      deletedAt: null,
    );
    gateway.remoteProfiles['user-b'] = const UserProfile(
      id: 'user-b',
      username: 'family_b',
      displayName: '妈妈',
      avatarKey: 'lotus_pink',
    );

    gateway.setUser(const AuthUserSummary(id: 'user-a', email: 'a@example.com'));
    await engine.syncNow();

    final Cat? mergedCat = await catRepo.getById(localCat.id);
    expect(mergedCat?.name, '大橘座');
    expect(mergedCat?.avatarPath, 'photos/local-avatar.jpg');
    expect(mergedCat?.sortOrder, localCat.sortOrder);

    final CatRecord? mergedRec = await recRepo.getById(localRec.id);
    expect(mergedRec?.textValue, '家人修改后的日记');
    expect(mergedRec?.photoPaths, localRec.photoPaths);
    expect(mergedRec?.createdBy, 'user-b');
  });

  test('首次拉取新加入的共享小猫时自动铺设 4 块本地默认磁贴，磁贴改动绝不进入云同步队列', () async {
    gateway.remoteCats['shared-cat-1'] = const RemoteCatRow(
      id: 'shared-cat-1',
      shareCode: 'CAT-B2C3D4E5',
      ownerId: 'user-owner',
      myRole: CatRole.admin,
      name: '布丁',
      birthday: null,
      gender: 'female',
      breed: '布偶',
      isNeutered: true,
      adoptedAt: null,
      themeColorIndex: 3,
      createdAt: 1000,
      updatedAt: 1000,
      deletedAt: null,
    );

    gateway.setUser(const AuthUserSummary(id: 'user-admin', email: 'b@example.com'));
    await engine.syncNow();

    final TileRepository tileRepo = TileRepository(db);
    final List<Tile> tiles = await tileRepo.watchForCat('shared-cat-1').first;
    expect(tiles.length, 4);

    await tileRepo.remove('shared-cat-1', RecordType.bath);
    final List<SyncOutboxData> outbox = await db.select(db.syncOutbox).get();
    expect(outbox, isEmpty);
  });

  test('游客模式已有本地猫 -> 登录后合并上传严格先推猫再推记录与提醒规则', () async {
    final CatRepository catRepo = CatRepository(db);
    final RecordRepository recRepo = RecordRepository(db);
    final Cat guestCat = await catRepo.create(name: '游客橘猫');
    await recRepo.add(
      catId: guestCat.id,
      type: RecordType.weight,
      occurredAt: DateTime(2026, 12, 7, 9),
      numValue: 4.6,
    );

    expect(await engine.countLocalUnboundCats(), 1);

    engine.setAwaitingMergeDecision(true);
    gateway.setUser(const AuthUserSummary(id: 'user-a', email: 'a@example.com'));
    await engine.adoptLocalCatsForCurrentUser();

    expect(gateway.pushLog.first, 'cat:${guestCat.id}');
    expect(gateway.remoteCats.containsKey(guestCat.id), isTrue);
    expect(gateway.remoteRecords.length, 1);

    final CatCloudMetaData? meta = await (db.select(
      db.catCloudMeta,
    )..where((CatCloudMeta m) => m.catId.equals(guestCat.id))).getSingleOrNull();
    expect(meta?.syncedToCloud, isTrue);
    expect(meta?.shareCode, 'CAT-A7K9M2P4');
    expect(meta?.myRole, 'owner');
    expect(await engine.pendingOutboxCount(), 0);
  });

  test('离线双端修改同猫同类型提醒规则时自动收敛为云端权威 UUID，不触发唯一索引冲突', () async {
    // 先在离线状态下本地创建猫并修改洗澡规则，同时另一设备已在云端建立权威 UUID 规则
    final CatRepository catRepo = CatRepository(
      db,
      shouldQueueSync: () => true,
    );
    final ReminderRepository reminderRepo = ReminderRepository(
      db,
      shouldQueueSync: () => true,
    );

    final Cat cat = await catRepo.create(name: '雪球');
    gateway.remoteRules['canonical-bath-rule'] = RemoteReminderRuleRow(
      id: 'canonical-bath-rule',
      catId: cat.id,
      recordType: RecordType.bath.storageKey,
      intervalDays: 30,
      advanceDays: 3,
      enabled: true,
      createdAt: 1000,
      updatedAt: 1000,
      deletedAt: null,
    );

    await reminderRepo.upsert(
      catId: cat.id,
      type: RecordType.bath,
      intervalDays: 21,
      advanceDays: 2,
      enabled: true,
    );

    gateway.setUser(const AuthUserSummary(id: 'user-a', email: 'a@example.com'));
    await engine.syncNow();

    final ReminderRule? localRule = await reminderRepo
        .watchRule(cat.id, RecordType.bath)
        .first;
    expect(localRule?.id, 'canonical-bath-rule');
    expect(localRule?.intervalDays, 21);
  });

  test('被移出共同管理或远端创建者删猫时清理本机缓存与照片，退出登录回到干净游客态', () async {
    final CatRepository catRepo = CatRepository(db);
    final Cat cat = await catRepo.create(
      name: '奶茶',
      avatarPath: 'photos/naicha.jpg',
    );
    await db
        .into(db.catCloudMeta)
        .insert(
          CatCloudMetaCompanion.insert(
            catId: cat.id,
            shareCode: const Value<String?>('CAT-11112222'),
            ownerId: const Value<String?>('user-owner'),
            myRole: const Value<String?>('admin'),
            syncedToCloud: const Value<bool>(true),
          ),
        );

    // 模拟被创建者移出：云端 bundle.cats 不再包含这只猫
    gateway.setUser(const AuthUserSummary(id: 'user-admin', email: 'b@example.com'));
    await engine.syncNow();

    expect(await catRepo.getById(cat.id), isNull);
    expect(photos.deletedPaths, contains('photos/naicha.jpg'));

    // 退出登录
    await engine.signOutAndClearLocalData();
    expect(engine.state.status, SyncStatus.guest);
    expect(gateway.realtimeDisconnected, isTrue);
  });

  test('Realtime 忽略本人操作回声，仅对他人广播触发增量拉取', () async {
    gateway.setUser(const AuthUserSummary(id: 'user-a', email: 'a@example.com'));
    await engine.syncNow();
    final int beforePulls = gateway.pullCallCount;

    // 本人回声 -> 不触发拉取
    gateway.emitRealtimeEvent('cat:cat-1', 'cat_sync', <String, dynamic>{
      'actor': 'user-a',
      'table': 'records',
    });
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(gateway.pullCallCount, beforePulls);

    // 另一管理员变更 -> 触发拉取
    gateway.emitRealtimeEvent('cat:cat-1', 'cat_sync', <String, dynamic>{
      'actor': 'user-b',
      'table': 'records',
    });
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(gateway.pullCallCount, greaterThan(beforePulls));
  });

  test('猫咪头像会上传和下载同步，记录照片严格保留本机不同步', () async {
    final CatRepository catRepo = CatRepository(
      db,
      shouldQueueSync: () => true,
    );
    final RecordRepository recRepo = RecordRepository(
      db,
      shouldQueueSync: () => true,
    );

    final Uint8List avatarV1 = Uint8List.fromList(<int>[1, 2, 3, 4, 5, 6]);
    photos.files['photos/local-avatar-v1.jpg'] = avatarV1;
    final Cat localCat = await catRepo.create(
      name: '麻薯',
      avatarPath: 'photos/local-avatar-v1.jpg',
    );
    final CatRecord localRec = await recRepo.add(
      catId: localCat.id,
      type: RecordType.diary,
      occurredAt: DateTime(2026, 12, 7, 11),
      textValue: '带本地照片的日记',
      photoPaths: <String>['photos/local-record-only.jpg'],
    );

    // 1. 推送上传：猫咪头像上传到云端，记录照片绝不上传
    gateway.setUser(const AuthUserSummary(id: 'user-a', email: 'a@example.com'));
    await engine.syncNow();

    expect(gateway.avatarUploadCount, 1);
    expect(gateway.remoteAvatars[localCat.id], avatarV1);
    final String? uploadedVersion = gateway.remoteCats[localCat.id]?.avatarVersion;
    expect(uploadedVersion, isNotNull);

    // 2. 另一端更新猫咪头像并更新记录正文 -> 拉取后更新本机猫咪头像，但保留本机记录照片
    final Uint8List avatarV2 = Uint8List.fromList(<int>[9, 8, 7, 6, 5, 4, 3]);
    gateway.remoteAvatars[localCat.id] = avatarV2;
    gateway.remoteCats[localCat.id] = RemoteCatRow(
      id: localCat.id,
      shareCode: 'CAT-A7K9M2P4',
      ownerId: 'user-a',
      myRole: CatRole.owner,
      name: '小麻薯',
      birthday: null,
      gender: 'female',
      breed: null,
      isNeutered: false,
      adoptedAt: null,
      themeColorIndex: 1,
      avatarVersion: 'remote-v2-hash',
      createdAt: localCat.createdAt,
      updatedAt: localCat.updatedAt + 5000,
      deletedAt: null,
    );
    gateway.remoteRecords[localRec.id] = RemoteRecordRow(
      id: localRec.id,
      catId: localCat.id,
      type: RecordType.diary.storageKey,
      occurredAt: localRec.occurredAt,
      numValue: null,
      textValue: '远端更新后的正文',
      extraJson: null,
      createdBy: 'user-b',
      createdAt: localRec.createdAt,
      updatedAt: localRec.updatedAt + 5000,
      deletedAt: null,
    );

    await engine.syncNow(forceFullPull: true);
    expect(gateway.lastPullCursors, isEmpty);
    expect(gateway.avatarDownloadCount, 1);

    final Cat? updatedCat = await catRepo.getById(localCat.id);
    expect(updatedCat?.name, '小麻薯');
    expect(updatedCat?.avatarPath, isNotNull);
    expect(updatedCat?.avatarPath, isNot('photos/local-avatar-v1.jpg'));
    expect(await photos.readBytes(updatedCat!.avatarPath!), avatarV2);
    expect(photos.deletedPaths, contains('photos/local-avatar-v1.jpg'));

    final CatRecord? updatedRec = await recRepo.getById(localRec.id);
    expect(updatedRec?.textValue, '远端更新后的正文');
    expect(updatedRec?.photoPaths, localRec.photoPaths);

    // 3. 远端移除猫咪头像 -> 拉取后清除本机猫咪头像并回收旧文件
    final String downloadedPath = updatedCat.avatarPath!;
    gateway.remoteAvatars.remove(localCat.id);
    gateway.remoteCats[localCat.id] = RemoteCatRow(
      id: localCat.id,
      shareCode: 'CAT-A7K9M2P4',
      ownerId: 'user-a',
      myRole: CatRole.owner,
      name: '小麻薯',
      birthday: null,
      gender: 'female',
      breed: null,
      isNeutered: false,
      adoptedAt: null,
      themeColorIndex: 1,
      avatarVersion: null,
      createdAt: localCat.createdAt,
      updatedAt: localCat.updatedAt + 10000,
      deletedAt: null,
    );
    await engine.syncNow();
    final Cat? clearedCat = await catRepo.getById(localCat.id);
    expect(clearedCat?.avatarPath, isNull);
    expect(photos.deletedPaths, contains(downloadedPath));
  });
}

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../models/enums.dart';
import 'web_database_options.dart';

part 'database.g.dart';

/// 所有表共用的同步预埋列。
///
/// 一期不实现云同步，但每行从第一天起就带创建/更新时间与软删除标记。
/// 二期接云时冲突策略是基于 [updatedAt] 的 LWW，删除靠 [deletedAt] 传播——
/// 若一期用硬删除，二期就无法把「这行被删了」同步给其他设备。
mixin SyncColumns on Table {
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  /// null 表示未删除。所有查询都必须过滤此列。
  IntColumn get deletedAt => integer().nullable()();
}

class Cats extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get name => text()();

  /// 相对 AppDocuments 的路径，如 `photos/<uuid>.jpg`。
  TextColumn get avatarPath => text().nullable()();

  IntColumn get birthday => integer().nullable()();
  TextColumn get gender =>
      textEnum<Gender>().withDefault(const Constant('unknown'))();
  TextColumn get breed => text().nullable()();
  BoolColumn get isNeutered => boolean().withDefault(const Constant(false))();
  IntColumn get adoptedAt => integer().nullable()();

  /// 指向 `catThemePalette` 的索引而非色值，换配色时整体跟随。
  IntColumn get themeColorIndex => integer().withDefault(const Constant(0))();

  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

/// 全部 16 种记录共用一张表。
///
/// 每种类型独立建表会变成 16 张表 + 16 个 DAO，而首页磁贴要查「每种类型的
/// 最近一条」，那就是 16 路 UNION。这些类型的字段高度重叠（都有时间、备注、
/// 照片），真正的差异只有一两个字段，用 [extraJson] 兜住即可。
///
/// 代价：[extraJson] 无法被 SQL 索引或筛选。但本系统从不按其内容查询，
/// 只在渲染时解析。
@DataClassName('CatRecord') // 不能叫 Record——与 Dart 3 内置记录类型冲突
class Records extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get catId => text().references(Cats, #id)();

  /// [RecordType.storageKey]。用 text 而非 textEnum：数据库里可能残留
  /// 本版本不认识的类型，textEnum 遇到未知值会抛异常。
  TextColumn get type => text()();

  /// 事件**发生**时间（epoch ms），区别于 createdAt 的录入时间。
  IntColumn get occurredAt => integer()();

  /// 体重 kg / 体温 ℃。
  RealColumn get numValue => real().nullable()();

  /// 药名 / 粮牌子 / 日记正文 / 备注。
  TextColumn get textValue => text().nullable()();

  /// 类型特有字段，如 `{"vaccineKind":"猫三联"}`。
  TextColumn get extraJson => text().nullable()();

  /// JSON 数组字符串，元素为相对路径（仅存本机，不随云同步）。
  TextColumn get photoPaths => text().nullable()();

  /// 云同步录入人 user_id（UUID）；游客模式或旧数据为 null。
  TextColumn get createdBy => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

/// 首页磁贴布局。每只猫独立一套。
class Tiles extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get catId => text().references(Cats, #id)();
  TextColumn get recordType => text()();
  TextColumn get size =>
      textEnum<TileSize>().withDefault(const Constant('small'))();
  IntColumn get sortOrder => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

/// 周期提醒规则。每只猫每种类型至多一条。
class ReminderRules extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get catId => text().references(Cats, #id)();
  TextColumn get recordType => text()();
  IntColumn get intervalDays => integer()();

  /// 提前几天推送通知。
  IntColumn get advanceDays => integer().withDefault(const Constant(3))();

  BoolColumn get enabled => boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

/// 本地待推送的云同步队列（按 entityType + entityId 去重合并）。
class SyncOutbox extends Table {
  /// 'cat' | 'record' | 'reminder_rule'
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  IntColumn get queuedAt => integer()();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{entityType, entityId};
}

/// 每只猫的本地云同步元数据（唯一短码、角色、所属创建者与增量拉取游标）。
class CatCloudMeta extends Table {
  TextColumn get catId => text()();
  TextColumn get shareCode => text().nullable()();
  TextColumn get ownerId => text().nullable()();

  /// 'owner' | 'admin'
  TextColumn get myRole => text().nullable()();

  /// 上次增量拉取成功的服务端 ISO-8601 时间戳（按猫独立，确保新加入的猫全量回补）。
  TextColumn get lastCursor => text().nullable()();

  /// 已与云端对齐的猫咪头像版本号（用于按需增量下载与检测移除）。
  TextColumn get syncedAvatarVersion => text().nullable()();

  /// 已上传或下载对齐的本地头像相对路径（避免重复上传同一头像文件）。
  TextColumn get syncedAvatarPath => text().nullable()();

  BoolColumn get syncedToCloud =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{catId};
}

/// 共同管理员与记录录入人的本地档案快照（供离线展示昵称与预设头像）。
class CachedProfiles extends Table {
  TextColumn get userId => text()();
  TextColumn get username => text()();
  TextColumn get displayName => text()();
  TextColumn get avatarKey =>
      text().withDefault(const Constant('cream_paw'))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{userId};
}

/// 每只猫的共同管理员关系缓存。
class CatMembersCache extends Table {
  TextColumn get catId => text()();
  TextColumn get userId => text()();
  TextColumn get role => text()();
  IntColumn get joinedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{catId, userId};
}

@DriftDatabase(
  tables: <Type>[
    Cats,
    Records,
    Tiles,
    ReminderRules,
    SyncOutbox,
    CatCloudMeta,
    CachedProfiles,
    CatMembersCache,
  ],
)
class AppDatabase extends _$AppDatabase {
  /// 传入 [executor] 用于测试（内存库）；不传则打开磁盘上的正式库。
  AppDatabase([QueryExecutor? executor])
    : super(
        executor ??
            driftDatabase(name: 'cat_app', web: persistentWebDatabaseOptions()),
      );

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();

      // 首页磁贴的核心查询：某猫某类型的最近一条记录。
      await customStatement(
        'CREATE INDEX records_cat_type_time '
        'ON records (cat_id, type, occurred_at DESC)',
      );
      await customStatement(
        'CREATE INDEX records_cat_alive ON records (cat_id, deleted_at)',
      );

      // 部分唯一索引：同一只猫的同一种类型只能有一块存活的磁贴/一条存活的规则。
      // 加 WHERE 是因为软删除后的旧行必须允许与新行共存，
      // 否则「移除磁贴再加回来」会被唯一约束拒绝。
      await customStatement(
        'CREATE UNIQUE INDEX tiles_cat_type_alive '
        'ON tiles (cat_id, record_type) WHERE deleted_at IS NULL',
      );
      await customStatement(
        'CREATE UNIQUE INDEX reminder_cat_type_alive '
        'ON reminder_rules (cat_id, record_type) WHERE deleted_at IS NULL',
      );
    },
    onUpgrade: (Migrator m, int from, int to) async {
      if (from < 2) {
        await m.addColumn(records, records.createdBy);
        await m.createTable(syncOutbox);
        await m.createTable(catCloudMeta);
        await m.createTable(cachedProfiles);
        await m.createTable(catMembersCache);
      }
      if (from < 3) {
        await m.addColumn(catCloudMeta, catCloudMeta.syncedAvatarVersion);
        await m.addColumn(catCloudMeta, catCloudMeta.syncedAvatarPath);
      }
    },
    beforeOpen: (OpeningDetails details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}

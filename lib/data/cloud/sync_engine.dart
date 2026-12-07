import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../db/database.dart';
import '../models/enums.dart';
import '../models/record_payload.dart';
import '../models/record_type.dart';
import '../photo/photo_store.dart';
import 'cloud_error_mapper.dart';
import 'cloud_gateway.dart';
import 'cloud_models.dart';

/// 本地优先（Drift SQLite）+ 增量云同步 + Realtime 私有 Broadcast 引擎。
///
/// 核心保障：
/// 1. 猫咪头像按版本号云同步；记录照片永远不同步（严格保留本机 `records.photoPaths`）。
/// 2. 布局永远不同步：`tiles` 仅存本地；新拉取到的共享猫咪自动在本地铺设默认 4 块磁贴。
/// 3. 免费版省额度：每次同步仅 1 次 `pull_sync_bundle` RPC，按猫维护游标；头像仅在版本变更时
///    按需上传/下载；Realtime 采用私有 Broadcast 轻量信号，忽略本人触发的回声。
class SyncEngine {
  SyncEngine({
    required this._db,
    required this._gateway,
    required this._photos,
    DateTime Function()? now,
    String Function()? newId,
  }) : _now = now ?? DateTime.now,
       _newId = newId ?? _uuidV4 {
    _outboxSub = _db.select(_db.syncOutbox).watch().listen((rows) {
      _emitState(_state.copyWith(pendingCount: rows.length));
    });
    _authSub = _gateway.authStateChanges.listen(_onAuthChanged);
    final AuthUserSummary? initialUser = _gateway.currentUser;
    if (initialUser != null) {
      _activeUserId = initialUser.id;
      _emitState(_state.copyWith(status: SyncStatus.idle));
      unawaited(_bootstrapSignedInUser(initialUser.id));
    }
  }

  static String _uuidV4() => const Uuid().v4();

  static const List<(RecordType, TileSize)> _defaultTiles =
      <(RecordType, TileSize)>[
        (RecordType.weight, TileSize.wide),
        (RecordType.dewormInternal, TileSize.small),
        (RecordType.bath, TileSize.small),
        (RecordType.vaccine, TileSize.small),
      ];

  final AppDatabase _db;
  final CloudGateway _gateway;
  final PhotoStore _photos;
  final DateTime Function() _now;
  final String Function() _newId;

  final StreamController<SyncUiState> _stateController =
      StreamController<SyncUiState>.broadcast();
  final StreamController<String> _sharingEventController =
      StreamController<String>.broadcast();

  StreamSubscription<List<SyncOutboxData>>? _outboxSub;
  StreamSubscription<AuthUserSummary?>? _authSub;

  Timer? _debounceTimer;
  Timer? _retryTimer;
  int _consecutiveFailures = 0;
  bool _disposed = false;
  bool _syncing = false;
  bool _rerunRequested = false;
  bool _rerunForceFullPull = false;
  Completer<void>? _activeSyncCompleter;
  Object? _lastSyncError;
  final Set<String> _attemptedAvatarBackfills = <String>{};
  String? _activeUserId;
  bool _awaitingLocalMergeDecision = false;

  SyncUiState _state = const SyncUiState();

  SyncUiState get state => _state;
  Stream<SyncUiState> get stateStream => _stateController.stream;

  /// 当收到成员/邀请变更广播或同步完成时推送事件，供邀请与共同管理页自动刷新。
  Stream<String> get sharingEvents => _sharingEventController.stream;

  bool get isSignedIn => _gateway.currentUser != null;
  String? get currentUserId => _gateway.currentUser?.id;

  /// 登录流程中正在弹窗询问用户如何处理本地游客猫咪时，暂缓自动同步以免混淆。
  void setAwaitingMergeDecision(bool awaiting) {
    _awaitingLocalMergeDecision = awaiting;
  }

  void _emitState(SyncUiState next) {
    if (_disposed) return;
    _state = next;
    _stateController.add(next);
  }

  Future<void> _onAuthChanged(AuthUserSummary? user) async {
    if (_disposed) return;
    if (user == null) {
      _activeUserId = null;
      _debounceTimer?.cancel();
      _retryTimer?.cancel();
      _consecutiveFailures = 0;
      await _gateway.disconnectRealtime();
      _emitState(
        const SyncUiState(
          status: SyncStatus.guest,
          pendingCount: 0,
          incomingInvitesCount: 0,
          realtimeConnected: false,
        ),
      );
      return;
    }

    if (_activeUserId != user.id) {
      _activeUserId = user.id;
      _consecutiveFailures = 0;
      _emitState(
        _state.copyWith(
          status: SyncStatus.idle,
          clearError: true,
        ),
      );
      if (!_awaitingLocalMergeDecision) {
        await _bootstrapSignedInUser(user.id);
      }
    }
  }

  Future<void> _bootstrapSignedInUser(String userId) async {
    if (_disposed || _activeUserId != userId) return;
    await syncNow();
  }

  /// 本地 Repository 写入并入队后调用，防抖 300ms 合并高频修改再推送。
  void schedulePush() {
    if (_disposed || !isSignedIn || _awaitingLocalMergeDecision) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (!_disposed && isSignedIn && !_awaitingLocalMergeDecision) {
        unawaited(syncNow());
      }
    });
  }

  /// App 回到前台时调用：立即增量同步并确保 Realtime 频道活跃。
  Future<void> onAppResumed() async {
    if (_disposed || !isSignedIn || _awaitingLocalMergeDecision) return;
    await syncNow();
  }

  /// 统计本机尚未绑定到云端的存活猫咪数（用于游客首次登录时弹窗确认合并）。
  Future<int> countLocalUnboundCats() async {
    final List<Cat> aliveCats = await (_db.select(
      _db.cats,
    )..where((Cats c) => c.deletedAt.isNull())).get();
    if (aliveCats.isEmpty) return 0;
    final List<CatCloudMetaData> metas = await _db.select(_db.catCloudMeta).get();
    final Set<String> syncedIds = <String>{
      for (final CatCloudMetaData m in metas)
        if (m.syncedToCloud) m.catId,
    };
    return aliveCats.where((Cat c) => !syncedIds.contains(c.id)).length;
  }

  /// 将本机游客猫咪及其存活记录、提醒规则全部入队，合并上传至当前登录账号。
  Future<void> adoptLocalCatsForCurrentUser() async {
    final AuthUserSummary? user = _gateway.currentUser;
    if (user == null) return;
    final int ts = _now().millisecondsSinceEpoch;

    await _db.transaction(() async {
      final List<Cat> aliveCats = await (_db.select(
        _db.cats,
      )..where((Cats c) => c.deletedAt.isNull())).get();
      final List<CatCloudMetaData> metas = await _db
          .select(_db.catCloudMeta)
          .get();
      final Set<String> alreadySynced = <String>{
        for (final CatCloudMetaData m in metas)
          if (m.syncedToCloud) m.catId,
      };

      for (final Cat cat in aliveCats) {
        if (alreadySynced.contains(cat.id)) continue;
        await _db
            .into(_db.syncOutbox)
            .insertOnConflictUpdate(
              SyncOutboxCompanion.insert(
                entityType: 'cat',
                entityId: cat.id,
                queuedAt: ts,
              ),
            );

        final List<CatRecord> records =
            await (_db.select(_db.records)..where(
                  (Records r) => r.catId.equals(cat.id) & r.deletedAt.isNull(),
                ))
                .get();
        for (final CatRecord rec in records) {
          if (rec.createdBy == null) {
            await (_db.update(
              _db.records,
            )..where((Records r) => r.id.equals(rec.id))).write(
              RecordsCompanion(createdBy: Value<String?>(user.id)),
            );
          }
          await _db
              .into(_db.syncOutbox)
              .insertOnConflictUpdate(
                SyncOutboxCompanion.insert(
                  entityType: 'record',
                  entityId: rec.id,
                  queuedAt: ts,
                ),
              );
        }

        final List<ReminderRule> rules =
            await (_db.select(_db.reminderRules)..where(
                  (ReminderRules r) =>
                      r.catId.equals(cat.id) & r.deletedAt.isNull(),
                ))
                .get();
        for (final ReminderRule rule in rules) {
          await _db
              .into(_db.syncOutbox)
              .insertOnConflictUpdate(
                SyncOutboxCompanion.insert(
                  entityType: 'reminder_rule',
                  entityId: rule.id,
                  queuedAt: ts,
                ),
              );
        }
      }
    });

    _awaitingLocalMergeDecision = false;
    await syncNow();
  }

  /// 清空本机数据并仅拉取云端数据（用于登录时选择“仅使用云端”）。
  Future<void> clearLocalDataAndPullCloud() async {
    await _clearAllLocalTablesAndPhotos();
    _awaitingLocalMergeDecision = false;
    await syncNow();
  }

  Future<int> pendingOutboxCount() async {
    final List<SyncOutboxData> rows = await _db.select(_db.syncOutbox).get();
    return rows.length;
  }

  /// 退出登录：断开 Realtime、注销会话、清空云端缓存的本机数据，回到干净游客态。
  Future<void> signOutAndClearLocalData() async {
    _debounceTimer?.cancel();
    _retryTimer?.cancel();
    _awaitingLocalMergeDecision = false;
    await _gateway.signOut();
    await _clearAllLocalTablesAndPhotos();
    _activeUserId = null;
    _emitState(const SyncUiState(status: SyncStatus.guest));
  }

  /// 共同管理员退出某只猫：通知云端退出后，仅从本机移除该猫相关数据（不影响其他成员）。
  Future<void> leaveSharedCat(String catId) async {
    await _gateway.leaveCat(catId);
    final Set<String> photosToDelete = await _purgeLocalCatHard(catId);
    await _deletePhotosBestEffort(photosToDelete);
    await _refreshRealtimeSubscriptions();
    _sharingEventController.add('left:$catId');
  }

  Future<void> _clearAllLocalTablesAndPhotos() async {
    final Set<String> photoPaths = <String>{};
    await _db.transaction(() async {
      final List<Cat> cats = await _db.select(_db.cats).get();
      for (final Cat c in cats) {
        final String? p = c.avatarPath?.trim();
        if (p != null && p.isNotEmpty) photoPaths.add(p);
      }
      final List<CatRecord> records = await _db.select(_db.records).get();
      for (final CatRecord r in records) {
        photoPaths.addAll(ParsedRecordPayload.parse(r).photoPaths);
      }
      await _db.delete(_db.syncOutbox).go();
      await _db.delete(_db.catMembersCache).go();
      await _db.delete(_db.catCloudMeta).go();
      await _db.delete(_db.cachedProfiles).go();
      await _db.delete(_db.records).go();
      await _db.delete(_db.tiles).go();
      await _db.delete(_db.reminderRules).go();
      await _db.delete(_db.cats).go();
    });
    await _deletePhotosBestEffort(photoPaths);
  }

  /// 执行一次完整的「先推后拉 + 订阅对齐」同步循环（串行单飞防重入）。
  ///
  /// - [forceFullPull] 为 `true` 时忽略本地游标，强制向云端完整对齐所有数据与头像。
  /// - [rethrowOnError] 为 `true` 时在记录错误状态后继续抛出异常，便于手动刷新弹出提示。
  Future<void> syncNow({
    bool forceFullPull = false,
    bool rethrowOnError = false,
  }) async {
    if (_disposed || !isSignedIn || _awaitingLocalMergeDecision) return;
    if (_syncing) {
      _rerunRequested = true;
      if (forceFullPull) _rerunForceFullPull = true;
      final Future<void>? active = _activeSyncCompleter?.future;
      if (active != null) {
        await active;
      }
      if (rethrowOnError && _lastSyncError != null) {
        throw _lastSyncError!;
      }
      return;
    }

    _syncing = true;
    _lastSyncError = null;
    final Completer<void> completer = Completer<void>();
    _activeSyncCompleter = completer;
    _retryTimer?.cancel();
    _emitState(_state.copyWith(status: SyncStatus.syncing, clearError: true));

    bool nextForceFullPull = forceFullPull;
    Object? caughtError;
    StackTrace? caughtStack;
    try {
      do {
        _rerunRequested = false;
        final bool runFullPull = nextForceFullPull || _rerunForceFullPull;
        nextForceFullPull = false;
        _rerunForceFullPull = false;

        final String? uid = _gateway.currentUser?.id;
        if (uid == null) break;

        await _pushOutbox();
        await _pullAndMerge(uid, forceFullPull: runFullPull);
        await _refreshRealtimeSubscriptions();
      } while (_rerunRequested && !_disposed && isSignedIn);

      _consecutiveFailures = 0;
      if (!_disposed && isSignedIn) {
        _emitState(
          _state.copyWith(
            status: SyncStatus.synced,
            lastSyncedAt: _now(),
            clearError: true,
          ),
        );
      }
    } catch (error, stackTrace) {
      caughtError = error;
      caughtStack = stackTrace;
      _lastSyncError = error;
      _consecutiveFailures++;
      if (!_disposed && isSignedIn) {
        _emitState(
          _state.copyWith(
            status: SyncStatus.error,
            lastError: mapCloudErrorMessage(error),
          ),
        );
        _scheduleRetry();
      }
    } finally {
      _syncing = false;
      if (!completer.isCompleted) {
        completer.complete();
      }
      if (identical(_activeSyncCompleter, completer)) {
        _activeSyncCompleter = null;
      }
    }

    if (rethrowOnError && caughtError != null) {
      Error.throwWithStackTrace(caughtError, caughtStack!);
    }
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    if (_disposed || !isSignedIn) return;
    final int seconds = math.min(
      45,
      3 * math.pow(2, math.min(_consecutiveFailures - 1, 4)).toInt(),
    );
    _retryTimer = Timer(Duration(seconds: seconds), () {
      if (!_disposed && isSignedIn && !_awaitingLocalMergeDecision) {
        unawaited(syncNow());
      }
    });
  }

  Future<void> _pushOutbox() async {
    final List<SyncOutboxData> items =
        await (_db.select(_db.syncOutbox)..orderBy(<OrderClauseGenerator<SyncOutbox>>[
              (SyncOutbox t) => OrderingTerm.asc(t.queuedAt),
            ]))
            .get();
    if (items.isEmpty) return;

    // 严格保证推送顺序：先 cat，再 record 与 reminder_rule（避免外键找不到父猫）
    final List<SyncOutboxData> ordered = <SyncOutboxData>[
      ...items.where((SyncOutboxData i) => i.entityType == 'cat'),
      ...items.where((SyncOutboxData i) => i.entityType != 'cat'),
    ];

    for (final SyncOutboxData item in ordered) {
      if (_disposed || !isSignedIn) return;
      try {
        switch (item.entityType) {
          case 'cat':
            await _pushCatItem(item);
          case 'record':
            await _pushRecordItem(item);
          case 'reminder_rule':
            await _pushReminderRuleItem(item);
          default:
            await _deleteOutboxItem(item);
        }
      } catch (error) {
        if (error is CloudActionException && error.permanent ||
            isPermanentSyncError(error)) {
          // 权限拒绝或父猫已删除等永久错误：丢弃过期队列项，避免堵死后续同步
          await _deleteOutboxItem(item);
          continue;
        }
        await (_db.update(_db.syncOutbox)..where(
              (SyncOutbox t) =>
                  t.entityType.equals(item.entityType) &
                  t.entityId.equals(item.entityId),
            ))
            .write(
              SyncOutboxCompanion(
                retryCount: Value<int>(item.retryCount + 1),
                lastError: Value<String?>(mapCloudErrorMessage(error)),
              ),
            );
        rethrow;
      }
    }
  }

  Future<void> _pushCatItem(SyncOutboxData item) async {
    final Cat? local = await (_db.select(
      _db.cats,
    )..where((Cats c) => c.id.equals(item.entityId))).getSingleOrNull();
    if (local == null) {
      await _deleteOutboxItem(item);
      return;
    }

    final CatCloudMetaData? prevMeta = await (_db.select(
      _db.catCloudMeta,
    )..where((CatCloudMeta m) => m.catId.equals(local.id))).getSingleOrNull();

    final String? localAvatarPath =
        local.avatarPath?.trim().isNotEmpty == true ? local.avatarPath!.trim() : null;

    RemoteCatRow remote;
    String? syncedAvatarVersion = prevMeta?.syncedAvatarVersion;
    String? syncedAvatarPath = prevMeta?.syncedAvatarPath;

    if (local.deletedAt != null) {
      remote = await _gateway.upsertCat(
        id: local.id,
        name: local.name,
        birthday: local.birthday,
        gender: local.gender.name,
        breed: local.breed,
        isNeutered: local.isNeutered,
        adoptedAt: local.adoptedAt,
        themeColorIndex: local.themeColorIndex,
        createdAt: local.createdAt,
        updatedAt: local.updatedAt,
        deletedAt: local.deletedAt,
      );
      if (prevMeta?.syncedAvatarVersion != null) {
        try {
          await _gateway.deleteCatAvatar(local.id);
        } catch (_) {
          // 软删猫后清理云端头像失败不阻断同步主流程。
        }
      }
      syncedAvatarVersion = null;
      syncedAvatarPath = null;
    } else if (localAvatarPath == null) {
      remote = await _gateway.upsertCat(
        id: local.id,
        name: local.name,
        birthday: local.birthday,
        gender: local.gender.name,
        breed: local.breed,
        isNeutered: local.isNeutered,
        adoptedAt: local.adoptedAt,
        themeColorIndex: local.themeColorIndex,
        createdAt: local.createdAt,
        updatedAt: local.updatedAt,
        deletedAt: null,
        avatarVersion: null,
        updateAvatar: true,
      );
      if (prevMeta?.syncedAvatarVersion != null) {
        try {
          await _gateway.deleteCatAvatar(local.id);
        } catch (_) {
          // 移除云端旧头像文件失败不阻断元数据对齐。
        }
      }
      syncedAvatarVersion = remote.avatarVersion;
      syncedAvatarPath = remote.avatarVersion == null ? null : syncedAvatarPath;
    } else if (prevMeta?.syncedToCloud == true &&
        prevMeta?.syncedAvatarPath == localAvatarPath &&
        prevMeta?.syncedAvatarVersion != null) {
      // 头像文件未发生变化，直接同步其余资料并沿用已有云端版本号，避免重复上传。
      remote = await _gateway.upsertCat(
        id: local.id,
        name: local.name,
        birthday: local.birthday,
        gender: local.gender.name,
        breed: local.breed,
        isNeutered: local.isNeutered,
        adoptedAt: local.adoptedAt,
        themeColorIndex: local.themeColorIndex,
        createdAt: local.createdAt,
        updatedAt: local.updatedAt,
        deletedAt: null,
        avatarVersion: prevMeta!.syncedAvatarVersion,
        updateAvatar: true,
      );
      syncedAvatarVersion = remote.avatarVersion ?? prevMeta.syncedAvatarVersion;
      syncedAvatarPath = localAvatarPath;
    } else {
      final Uint8List? avatarBytes = await _photos.readBytes(localAvatarPath);
      if (avatarBytes == null || avatarBytes.isEmpty) {
        // 本机图片缺失时只同步文字档案，不覆盖云端已有头像，并记录路径避免反复补传。
        remote = await _gateway.upsertCat(
          id: local.id,
          name: local.name,
          birthday: local.birthday,
          gender: local.gender.name,
          breed: local.breed,
          isNeutered: local.isNeutered,
          adoptedAt: local.adoptedAt,
          themeColorIndex: local.themeColorIndex,
          createdAt: local.createdAt,
          updatedAt: local.updatedAt,
          deletedAt: null,
          updateAvatar: false,
        );
        syncedAvatarVersion = remote.avatarVersion ?? prevMeta?.syncedAvatarVersion;
        syncedAvatarPath = localAvatarPath;
      } else {
        final String nextVersion = _avatarFingerprint(avatarBytes);
        if (prevMeta?.syncedToCloud != true) {
          // 新猫首次上云须先建立云端 cats 与 cat_members，使 Storage RLS 成员校验通过。
          await _gateway.upsertCat(
            id: local.id,
            name: local.name,
            birthday: local.birthday,
            gender: local.gender.name,
            breed: local.breed,
            isNeutered: local.isNeutered,
            adoptedAt: local.adoptedAt,
            themeColorIndex: local.themeColorIndex,
            createdAt: local.createdAt,
            updatedAt: local.updatedAt,
            deletedAt: null,
            updateAvatar: false,
          );
        }
        await _gateway.uploadCatAvatar(catId: local.id, bytes: avatarBytes);
        remote = await _gateway.upsertCat(
          id: local.id,
          name: local.name,
          birthday: local.birthday,
          gender: local.gender.name,
          breed: local.breed,
          isNeutered: local.isNeutered,
          adoptedAt: local.adoptedAt,
          themeColorIndex: local.themeColorIndex,
          createdAt: local.createdAt,
          updatedAt: local.updatedAt,
          deletedAt: null,
          avatarVersion: nextVersion,
          updateAvatar: true,
        );
        syncedAvatarVersion = remote.avatarVersion ?? nextVersion;
        syncedAvatarPath = localAvatarPath;
      }
    }

    await _db.transaction(() async {
      await _db
          .into(_db.catCloudMeta)
          .insertOnConflictUpdate(
            CatCloudMetaCompanion(
              catId: Value<String>(remote.id),
              shareCode: Value<String?>(remote.shareCode),
              ownerId: Value<String?>(remote.ownerId),
              myRole: Value<String?>(remote.myRole.wireValue),
              syncedAvatarVersion: Value<String?>(syncedAvatarVersion),
              syncedAvatarPath: Value<String?>(syncedAvatarPath),
              syncedToCloud: const Value<bool>(true),
            ),
          );
      // 仅当期间没有更新的本地编辑才移除该 outbox 项
      await (_db.delete(_db.syncOutbox)..where(
            (SyncOutbox t) =>
                t.entityType.equals('cat') &
                t.entityId.equals(item.entityId) &
                t.queuedAt.equals(item.queuedAt),
          ))
          .go();
    });
  }

  Future<void> _pushRecordItem(SyncOutboxData item) async {
    final CatRecord? local = await (_db.select(
      _db.records,
    )..where((Records r) => r.id.equals(item.entityId))).getSingleOrNull();
    if (local == null) {
      await _deleteOutboxItem(item);
      return;
    }

    final RemoteRecordRow remote = await _gateway.upsertRecord(
      id: local.id,
      catId: local.catId,
      type: local.type,
      occurredAt: local.occurredAt,
      numValue: local.numValue,
      textValue: local.textValue,
      extraJson: local.extraJson,
      createdAt: local.createdAt,
      updatedAt: local.updatedAt,
      deletedAt: local.deletedAt,
    );

    await _db.transaction(() async {
      if (remote.createdBy != null && local.createdBy == null) {
        await (_db.update(
          _db.records,
        )..where((Records r) => r.id.equals(local.id))).write(
          RecordsCompanion(createdBy: Value<String?>(remote.createdBy)),
        );
      }
      await (_db.delete(_db.syncOutbox)..where(
            (SyncOutbox t) =>
                t.entityType.equals('record') &
                t.entityId.equals(item.entityId) &
                t.queuedAt.equals(item.queuedAt),
          ))
          .go();
    });
  }

  Future<void> _pushReminderRuleItem(SyncOutboxData item) async {
    final ReminderRule? local = await (_db.select(
      _db.reminderRules,
    )..where((ReminderRules r) => r.id.equals(item.entityId))).getSingleOrNull();
    if (local == null) {
      await _deleteOutboxItem(item);
      return;
    }

    final RemoteReminderRuleRow remote = await _gateway.upsertReminderRule(
      id: local.id,
      catId: local.catId,
      recordType: local.recordType,
      intervalDays: local.intervalDays,
      advanceDays: local.advanceDays,
      enabled: local.enabled,
      createdAt: local.createdAt,
      updatedAt: local.updatedAt,
      deletedAt: local.deletedAt,
    );

    await _db.transaction(() async {
      if (remote.id != local.id) {
        // 离线双端对同猫同类型分别新建了规则，对齐为云端权威 UUID
        await (_db.delete(
          _db.reminderRules,
        )..where((ReminderRules r) => r.id.equals(local.id))).go();
        await _db
            .into(_db.reminderRules)
            .insertOnConflictUpdate(
              ReminderRulesCompanion.insert(
                id: remote.id,
                catId: remote.catId,
                recordType: remote.recordType,
                intervalDays: remote.intervalDays,
                advanceDays: Value<int>(remote.advanceDays),
                enabled: Value<bool>(remote.enabled),
                createdAt: remote.createdAt,
                updatedAt: remote.updatedAt,
                deletedAt: Value<int?>(remote.deletedAt),
              ),
            );
      }
      await (_db.delete(_db.syncOutbox)..where(
            (SyncOutbox t) =>
                t.entityType.equals('reminder_rule') &
                t.entityId.equals(item.entityId) &
                t.queuedAt.equals(item.queuedAt),
          ))
          .go();
    });
  }

  Future<void> _deleteOutboxItem(SyncOutboxData item) async {
    await (_db.delete(_db.syncOutbox)..where(
          (SyncOutbox t) =>
              t.entityType.equals(item.entityType) &
              t.entityId.equals(item.entityId) &
              t.queuedAt.equals(item.queuedAt),
        ))
        .go();
  }

  Future<void> _pullAndMerge(String userId, {bool forceFullPull = false}) async {
    final List<CatCloudMetaData> metas = await _db.select(_db.catCloudMeta).get();
    final Map<String, CatCloudMetaData> prevMetaByCatId =
        <String, CatCloudMetaData>{
          for (final CatCloudMetaData m in metas) m.catId: m,
        };
    final Map<String, String> cursors = forceFullPull
        ? const <String, String>{}
        : <String, String>{
            for (final CatCloudMetaData m in metas)
              if (m.lastCursor != null && m.lastCursor!.isNotEmpty)
                m.catId: m.lastCursor!,
          };

    final SyncBundle bundle = await _gateway.pullSyncBundle(cursors);
    final Set<String> photosToCleanup = <String>{};
    final List<_AvatarDownloadTask> avatarsToDownload = <_AvatarDownloadTask>[];
    final List<({String catId, String localPath})> avatarBackfillCandidates =
        <({String catId, String localPath})>[];
    final int nowMs = _now().millisecondsSinceEpoch;

    await _db.transaction(() async {
      // 1. 更新本人与共同管理员档案缓存
      final List<UserProfile> profiles = <UserProfile>[
        if (bundle.myProfile != null) bundle.myProfile!,
        ...bundle.profiles,
      ];
      for (final UserProfile p in profiles) {
        await _db
            .into(_db.cachedProfiles)
            .insertOnConflictUpdate(
              CachedProfilesCompanion.insert(
                userId: p.id,
                username: p.username,
                displayName: p.displayName,
                avatarKey: Value<String>(p.avatarKey),
                updatedAt: nowMs,
              ),
            );
      }

      // 2. 替换当前可访问猫咪的成员列表缓存
      await _db.delete(_db.catMembersCache).go();
      for (final RemoteCatMemberRow m in bundle.catMembers) {
        await _db
            .into(_db.catMembersCache)
            .insertOnConflictUpdate(
              CatMembersCacheCompanion.insert(
                catId: m.catId,
                userId: m.userId,
                role: m.role.wireValue,
                joinedAt: m.joinedAt.millisecondsSinceEpoch,
              ),
            );
      }

      final Set<String> remoteCatIds = <String>{
        for (final RemoteCatRow c in bundle.cats) c.id,
      };
      final Set<String> outboxCatIds = (await (_db.select(
        _db.syncOutbox,
      )..where((SyncOutbox o) => o.entityType.equals('cat'))).get())
          .map((SyncOutboxData o) => o.entityId)
          .toSet();
      final Set<String> outboxRecordIds = (await (_db.select(
        _db.syncOutbox,
      )..where((SyncOutbox o) => o.entityType.equals('record'))).get())
          .map((SyncOutboxData o) => o.entityId)
          .toSet();
      final Set<String> outboxRuleIds = (await (_db.select(
        _db.syncOutbox,
      )..where((SyncOutbox o) => o.entityType.equals('reminder_rule'))).get())
          .map((SyncOutboxData o) => o.entityId)
          .toSet();

      // 3. 清理已退出或被创建者移出的云端猫（仅影响本机缓存，不回写云端）
      final List<CatCloudMetaData> syncedLocalMetas = await (_db.select(
        _db.catCloudMeta,
      )..where((CatCloudMeta m) => m.syncedToCloud.equals(true))).get();
      for (final CatCloudMetaData meta in syncedLocalMetas) {
        if (!remoteCatIds.contains(meta.catId) &&
            !outboxCatIds.contains(meta.catId)) {
          photosToCleanup.addAll(await _purgeLocalCatInTx(meta.catId));
        }
      }

      // 4. 合并远端猫咪（严保本地 sortOrder，按版本同步猫咪头像，新猫自动铺默认磁贴）
      int nextSortOrder = await _maxCatSortOrder() + 1;
      for (final RemoteCatRow rc in bundle.cats) {
        final Cat? local = await (_db.select(
          _db.cats,
        )..where((Cats c) => c.id.equals(rc.id))).getSingleOrNull();
        final CatCloudMetaData? prevMeta = prevMetaByCatId[rc.id];
        final String? remoteAvatarVersion =
            rc.avatarVersion?.trim().isNotEmpty == true
            ? rc.avatarVersion!.trim()
            : null;
        String? nextSyncedAvatarVersion = prevMeta?.syncedAvatarVersion;
        String? nextSyncedAvatarPath = prevMeta?.syncedAvatarPath;

        if (local == null) {
          if (rc.deletedAt == null) {
            await _db
                .into(_db.cats)
                .insert(
                  CatsCompanion.insert(
                    id: rc.id,
                    name: rc.name,
                    avatarPath: const Value<String?>(null),
                    birthday: Value<int?>(rc.birthday),
                    gender: Value<Gender>(_parseGender(rc.gender)),
                    breed: Value<String?>(rc.breed),
                    isNeutered: Value<bool>(rc.isNeutered),
                    adoptedAt: Value<int?>(rc.adoptedAt),
                    themeColorIndex: Value<int>(rc.themeColorIndex),
                    sortOrder: Value<int>(nextSortOrder++),
                    createdAt: rc.createdAt,
                    updatedAt: rc.updatedAt,
                    deletedAt: const Value<int?>(null),
                  ),
                );
            await _seedDefaultTilesIfEmpty(rc.id, nowMs);
            if (remoteAvatarVersion != null) {
              avatarsToDownload.add(
                _AvatarDownloadTask(
                  catId: rc.id,
                  version: remoteAvatarVersion,
                  existingLocalPath: null,
                  verifyOnlyIfMissing: false,
                ),
              );
            }
          }
        } else if (rc.deletedAt != null) {
          if (local.deletedAt == null) {
            photosToCleanup.addAll(
              await _softDeleteLocalCatCascadeInTx(rc.id, rc.deletedAt!),
            );
          }
          nextSyncedAvatarVersion = null;
          nextSyncedAvatarPath = null;
        } else if (!outboxCatIds.contains(rc.id)) {
          final String? localAvatarPath =
              local.avatarPath?.trim().isNotEmpty == true
              ? local.avatarPath!.trim()
              : null;
          bool clearLocalAvatar = false;

          if (remoteAvatarVersion != null) {
            final bool versionMatches =
                prevMeta?.syncedAvatarVersion == remoteAvatarVersion &&
                localAvatarPath != null;
            avatarsToDownload.add(
              _AvatarDownloadTask(
                catId: rc.id,
                version: remoteAvatarVersion,
                existingLocalPath: localAvatarPath,
                verifyOnlyIfMissing: versionMatches,
              ),
            );
          } else if (localAvatarPath != null) {
            if (prevMeta?.syncedAvatarVersion != null &&
                rc.updatedAt >= local.updatedAt) {
              // 之前同步过头像，远端现在已清除头像 -> 同步移除本机头像。
              clearLocalAvatar = true;
              photosToCleanup.add(localAvatarPath);
              nextSyncedAvatarVersion = null;
              nextSyncedAvatarPath = null;
            } else if (prevMeta?.syncedAvatarVersion == null &&
                prevMeta?.syncedAvatarPath == null &&
                !_attemptedAvatarBackfills.contains('${rc.id}:$localAvatarPath')) {
              // 旧版本已上云的猫在本机有头像但尚未上传过 -> 事务外确认文件可读后再入队补传。
              avatarBackfillCandidates.add((
                catId: rc.id,
                localPath: localAvatarPath,
              ));
            }
          }

          if (rc.updatedAt >= local.updatedAt || clearLocalAvatar) {
            // 注意：显式不传 sortOrder，绝对保留个人猫咪排序！
            await (_db.update(
              _db.cats,
            )..where((Cats c) => c.id.equals(rc.id))).write(
              CatsCompanion(
                name: rc.updatedAt >= local.updatedAt
                    ? Value<String>(rc.name)
                    : const Value<String>.absent(),
                avatarPath: clearLocalAvatar
                    ? const Value<String?>(null)
                    : const Value<String?>.absent(),
                birthday: rc.updatedAt >= local.updatedAt
                    ? Value<int?>(rc.birthday)
                    : const Value<int?>.absent(),
                gender: rc.updatedAt >= local.updatedAt
                    ? Value<Gender>(_parseGender(rc.gender))
                    : const Value<Gender>.absent(),
                breed: rc.updatedAt >= local.updatedAt
                    ? Value<String?>(rc.breed)
                    : const Value<String?>.absent(),
                isNeutered: rc.updatedAt >= local.updatedAt
                    ? Value<bool>(rc.isNeutered)
                    : const Value<bool>.absent(),
                adoptedAt: rc.updatedAt >= local.updatedAt
                    ? Value<int?>(rc.adoptedAt)
                    : const Value<int?>.absent(),
                themeColorIndex: rc.updatedAt >= local.updatedAt
                    ? Value<int>(rc.themeColorIndex)
                    : const Value<int>.absent(),
                updatedAt: rc.updatedAt >= local.updatedAt
                    ? Value<int>(rc.updatedAt)
                    : const Value<int>.absent(),
              ),
            );
          }
        }

        await _db
            .into(_db.catCloudMeta)
            .insertOnConflictUpdate(
              CatCloudMetaCompanion.insert(
                catId: rc.id,
                shareCode: Value<String?>(rc.shareCode),
                ownerId: Value<String?>(rc.ownerId),
                myRole: Value<String?>(rc.myRole.wireValue),
                lastCursor: Value<String?>(bundle.serverNow),
                syncedAvatarVersion: Value<String?>(nextSyncedAvatarVersion),
                syncedAvatarPath: Value<String?>(nextSyncedAvatarPath),
                syncedToCloud: const Value<bool>(true),
              ),
            );
      }

      // 5. 合并远端记录（严保本机 photoPaths！）
      for (final RemoteRecordRow rr in bundle.records) {
        final Cat? parent = await (_db.select(
          _db.cats,
        )..where((Cats c) => c.id.equals(rr.catId))).getSingleOrNull();
        if (parent == null) continue;

        final CatRecord? local = await (_db.select(
          _db.records,
        )..where((Records r) => r.id.equals(rr.id))).getSingleOrNull();

        if (local == null) {
          if (rr.deletedAt == null) {
            await _db
                .into(_db.records)
                .insert(
                  RecordsCompanion.insert(
                    id: rr.id,
                    catId: rr.catId,
                    type: rr.type,
                    occurredAt: rr.occurredAt,
                    numValue: Value<double?>(rr.numValue),
                    textValue: Value<String?>(rr.textValue),
                    extraJson: Value<String?>(rr.extraJson),
                    photoPaths: const Value<String?>(null),
                    createdBy: Value<String?>(rr.createdBy),
                    createdAt: rr.createdAt,
                    updatedAt: rr.updatedAt,
                    deletedAt: const Value<int?>(null),
                  ),
                );
          }
        } else if (rr.deletedAt != null) {
          if (local.deletedAt == null) {
            photosToCleanup.addAll(ParsedRecordPayload.parse(local).photoPaths);
            await (_db.update(
              _db.records,
            )..where((Records r) => r.id.equals(rr.id))).write(
              RecordsCompanion(
                deletedAt: Value<int?>(rr.deletedAt),
                updatedAt: Value<int>(math.max(local.updatedAt, rr.updatedAt)),
              ),
            );
          }
        } else if (!outboxRecordIds.contains(rr.id) &&
            rr.updatedAt >= local.updatedAt) {
          // 严保本机 photoPaths 不被覆盖！
          await (_db.update(
            _db.records,
          )..where((Records r) => r.id.equals(rr.id))).write(
            RecordsCompanion(
              occurredAt: Value<int>(rr.occurredAt),
              numValue: Value<double?>(rr.numValue),
              textValue: Value<String?>(rr.textValue),
              extraJson: Value<String?>(rr.extraJson),
              createdBy: Value<String?>(rr.createdBy ?? local.createdBy),
              updatedAt: Value<int>(rr.updatedAt),
            ),
          );
        }
      }

      // 6. 合并远端提醒规则（处理自然键 (cat_id, record_type) 唯一索引收敛）
      for (final RemoteReminderRuleRow rule in bundle.reminderRules) {
        final Cat? parent = await (_db.select(
          _db.cats,
        )..where((Cats c) => c.id.equals(rule.catId))).getSingleOrNull();
        if (parent == null) continue;

        final ReminderRule? byId = await (_db.select(
          _db.reminderRules,
        )..where((ReminderRules r) => r.id.equals(rule.id))).getSingleOrNull();

        if (byId != null) {
          if (!outboxRuleIds.contains(byId.id) &&
              (rule.deletedAt != null || rule.updatedAt >= byId.updatedAt)) {
            await (_db.update(
              _db.reminderRules,
            )..where((ReminderRules r) => r.id.equals(byId.id))).write(
              ReminderRulesCompanion(
                intervalDays: Value<int>(rule.intervalDays),
                advanceDays: Value<int>(rule.advanceDays),
                enabled: Value<bool>(rule.enabled),
                updatedAt: Value<int>(rule.updatedAt),
                deletedAt: Value<int?>(rule.deletedAt ?? byId.deletedAt),
              ),
            );
          }
          continue;
        }

        if (rule.deletedAt == null) {
          final ReminderRule? aliveSameKey =
              await (_db.select(_db.reminderRules)..where(
                    (ReminderRules r) =>
                        r.catId.equals(rule.catId) &
                        r.recordType.equals(rule.recordType) &
                        r.deletedAt.isNull(),
                  ))
                  .getSingleOrNull();

          if (aliveSameKey != null) {
            if (outboxRuleIds.contains(aliveSameKey.id) &&
                aliveSameKey.updatedAt > rule.updatedAt) {
              continue;
            }
            // 用云端权威 id 替换本地临时 id，保证后续同步统一
            await (_db.delete(
              _db.reminderRules,
            )..where((ReminderRules r) => r.id.equals(aliveSameKey.id))).go();
          }

          await _db
              .into(_db.reminderRules)
              .insert(
                ReminderRulesCompanion.insert(
                  id: rule.id,
                  catId: rule.catId,
                  recordType: rule.recordType,
                  intervalDays: rule.intervalDays,
                  advanceDays: Value<int>(rule.advanceDays),
                  enabled: Value<bool>(rule.enabled),
                  createdAt: rule.createdAt,
                  updatedAt: rule.updatedAt,
                  deletedAt: const Value<int?>(null),
                ),
              );
        }
      }
    });

    await _downloadPendingAvatars(avatarsToDownload, photosToCleanup);
    await _deletePhotosBestEffort(photosToCleanup);
    if (avatarBackfillCandidates.isNotEmpty) {
      bool queuedAny = false;
      for (final ({String catId, String localPath}) candidate
          in avatarBackfillCandidates) {
        final String key = '${candidate.catId}:${candidate.localPath}';
        _attemptedAvatarBackfills.add(key);
        try {
          final Uint8List? bytes = await _photos.readBytes(candidate.localPath);
          if (bytes != null && bytes.isNotEmpty) {
            await _db
                .into(_db.syncOutbox)
                .insertOnConflictUpdate(
                  SyncOutboxCompanion.insert(
                    entityType: 'cat',
                    entityId: candidate.catId,
                    queuedAt: _now().millisecondsSinceEpoch,
                  ),
                );
            queuedAny = true;
          }
        } catch (_) {
          // 读取失败则不补传，避免死循环。
        }
      }
      if (queuedAny) {
        _rerunRequested = true;
      }
    }
    _emitState(
      _state.copyWith(incomingInvitesCount: bundle.incomingInvitesCount),
    );
    _sharingEventController.add('bundle_applied');
  }

  Future<void> _downloadPendingAvatars(
    List<_AvatarDownloadTask> tasks,
    Set<String> photosToCleanup,
  ) async {
    for (final _AvatarDownloadTask task in tasks) {
      if (_disposed || !isSignedIn) return;
      if (task.verifyOnlyIfMissing && task.existingLocalPath != null) {
        try {
          final Uint8List? existing = await _photos.readBytes(
            task.existingLocalPath!,
          );
          if (existing != null && existing.isNotEmpty) {
            continue;
          }
        } catch (_) {
          // 本地读取失败则尝试重新下载云端头像。
        }
      }

      Uint8List? bytes;
      try {
        bytes = await _gateway.downloadCatAvatar(
          task.catId,
          cacheNonce: task.version,
        );
      } catch (_) {
        // 单只猫头像下载失败不阻断其它文本与记录同步，下次同步自动重试。
        continue;
      }
      if (bytes == null || bytes.isEmpty || _disposed || !isSignedIn) continue;

      List<String> committed;
      try {
        committed = await _photos.commit(<PendingPhoto>[
          PendingPhoto(sourceName: 'avatar.jpg', bytes: bytes),
        ]);
      } catch (_) {
        continue;
      }
      if (committed.length != 1 || committed.single.trim().isEmpty) continue;
      final String newPath = committed.single;

      bool applied = false;
      String? obsoletePath;
      await _db.transaction(() async {
        final Cat? currentCat = await (_db.select(
          _db.cats,
        )..where((Cats c) => c.id.equals(task.catId))).getSingleOrNull();
        final SyncOutboxData? pendingLocalEdit = await (_db.select(
          _db.syncOutbox,
        )..where(
              (SyncOutbox o) =>
                  o.entityType.equals('cat') & o.entityId.equals(task.catId),
            ))
            .getSingleOrNull();

        if (currentCat == null ||
            currentCat.deletedAt != null ||
            pendingLocalEdit != null) {
          return;
        }
        obsoletePath = currentCat.avatarPath?.trim();
        await (_db.update(
          _db.cats,
        )..where((Cats c) => c.id.equals(task.catId))).write(
          CatsCompanion(avatarPath: Value<String?>(newPath)),
        );
        await (_db.update(
          _db.catCloudMeta,
        )..where((CatCloudMeta m) => m.catId.equals(task.catId))).write(
          CatCloudMetaCompanion(
            syncedAvatarVersion: Value<String?>(task.version),
            syncedAvatarPath: Value<String?>(newPath),
          ),
        );
        applied = true;
      });

      if (!applied) {
        photosToCleanup.add(newPath);
      } else if (obsoletePath != null &&
          obsoletePath!.isNotEmpty &&
          obsoletePath != newPath) {
        photosToCleanup.add(obsoletePath!);
      }
    }
  }

  /// 为头像字节生成稳定且紧凑的内容指纹（用于增量对比与绕过缓存）。
  static String _avatarFingerprint(Uint8List bytes) {
    // 双独立 32-bit FNV-1a 折叠哈希，兼容 Dart VM 与 Web JS 53-bit 安全整数。
    int h1 = 0x811c9dc5;
    int h2 = 0x01000193;
    for (int i = 0; i < bytes.length; i++) {
      final int b = bytes[i];
      h1 ^= b;
      h1 = (h1 * 0x01000193) & 0xffffffff;
      h2 ^= (b + i) & 0xff;
      h2 = (h2 * 0x85ebca6b) & 0xffffffff;
    }
    final String hex1 = h1.toRadixString(16).padLeft(8, '0');
    final String hex2 = h2.toRadixString(16).padLeft(8, '0');
    return 'v1_${bytes.length}_$hex1$hex2';
  }

  Future<void> _seedDefaultTilesIfEmpty(String catId, int ts) async {
    final List<Tile> existing =
        await (_db.select(_db.tiles)..where(
              (Tiles t) => t.catId.equals(catId) & t.deletedAt.isNull(),
            ))
            .get();
    if (existing.isNotEmpty) return;
    for (int i = 0; i < _defaultTiles.length; i++) {
      final (RecordType type, TileSize size) = _defaultTiles[i];
      await _db
          .into(_db.tiles)
          .insert(
            TilesCompanion.insert(
              id: _newId(),
              catId: catId,
              recordType: type.storageKey,
              size: Value<TileSize>(size),
              sortOrder: i,
              createdAt: ts,
              updatedAt: ts,
            ),
          );
    }
  }

  Future<int> _maxCatSortOrder() async {
    final Expression<int> maxOrder = _db.cats.sortOrder.max();
    final TypedResult? row = await (_db.selectOnly(
      _db.cats,
    )..addColumns(<Expression<Object>>[maxOrder])).getSingleOrNull();
    return row?.read(maxOrder) ?? -1;
  }

  Future<Set<String>> _softDeleteLocalCatCascadeInTx(
    String catId,
    int deletedAt,
  ) async {
    final Set<String> photos = <String>{};
    final Cat? cat = await (_db.select(
      _db.cats,
    )..where((Cats c) => c.id.equals(catId))).getSingleOrNull();
    if (cat?.avatarPath?.trim().isNotEmpty == true) {
      photos.add(cat!.avatarPath!.trim());
    }
    final List<CatRecord> records =
        await (_db.select(_db.records)..where(
              (Records r) => r.catId.equals(catId) & r.deletedAt.isNull(),
            ))
            .get();
    for (final CatRecord r in records) {
      photos.addAll(ParsedRecordPayload.parse(r).photoPaths);
    }

    await (_db.update(_db.cats)..where((Cats c) => c.id.equals(catId))).write(
      CatsCompanion(
        deletedAt: Value<int?>(deletedAt),
        updatedAt: Value<int>(deletedAt),
      ),
    );
    await (_db.update(
          _db.records,
        )..where((Records r) => r.catId.equals(catId) & r.deletedAt.isNull()))
        .write(
          RecordsCompanion(
            deletedAt: Value<int?>(deletedAt),
            updatedAt: Value<int>(deletedAt),
          ),
        );
    await (_db.update(
          _db.tiles,
        )..where((Tiles t) => t.catId.equals(catId) & t.deletedAt.isNull()))
        .write(
          TilesCompanion(
            deletedAt: Value<int?>(deletedAt),
            updatedAt: Value<int>(deletedAt),
          ),
        );
    await (_db.update(_db.reminderRules)..where(
          (ReminderRules r) => r.catId.equals(catId) & r.deletedAt.isNull(),
        ))
        .write(
          ReminderRulesCompanion(
            deletedAt: Value<int?>(deletedAt),
            updatedAt: Value<int>(deletedAt),
          ),
        );
    return photos;
  }

  Future<Set<String>> _purgeLocalCatHard(String catId) =>
      _db.transaction(() => _purgeLocalCatInTx(catId));

  Future<Set<String>> _purgeLocalCatInTx(String catId) async {
    final Set<String> photos = <String>{};
    final Cat? cat = await (_db.select(
      _db.cats,
    )..where((Cats c) => c.id.equals(catId))).getSingleOrNull();
    if (cat?.avatarPath?.trim().isNotEmpty == true) {
      photos.add(cat!.avatarPath!.trim());
    }
    final List<CatRecord> records = await (_db.select(
      _db.records,
    )..where((Records r) => r.catId.equals(catId))).get();
    for (final CatRecord r in records) {
      photos.addAll(ParsedRecordPayload.parse(r).photoPaths);
      await (_db.delete(_db.syncOutbox)..where(
            (SyncOutbox o) =>
                o.entityType.equals('record') & o.entityId.equals(r.id),
          ))
          .go();
    }
    final List<ReminderRule> rules = await (_db.select(
      _db.reminderRules,
    )..where((ReminderRules r) => r.catId.equals(catId))).get();
    for (final ReminderRule rule in rules) {
      await (_db.delete(_db.syncOutbox)..where(
            (SyncOutbox o) =>
                o.entityType.equals('reminder_rule') &
                o.entityId.equals(rule.id),
          ))
          .go();
    }
    await (_db.delete(_db.syncOutbox)..where(
          (SyncOutbox o) =>
              o.entityType.equals('cat') & o.entityId.equals(catId),
        ))
        .go();
    await (_db.delete(
      _db.catMembersCache,
    )..where((CatMembersCache m) => m.catId.equals(catId))).go();
    await (_db.delete(
      _db.catCloudMeta,
    )..where((CatCloudMeta m) => m.catId.equals(catId))).go();
    await (_db.delete(
      _db.records,
    )..where((Records r) => r.catId.equals(catId))).go();
    await (_db.delete(
      _db.tiles,
    )..where((Tiles t) => t.catId.equals(catId))).go();
    await (_db.delete(
      _db.reminderRules,
    )..where((ReminderRules r) => r.catId.equals(catId))).go();
    await (_db.delete(_db.cats)..where((Cats c) => c.id.equals(catId))).go();
    return photos;
  }

  Future<void> _refreshRealtimeSubscriptions() async {
    final String? uid = _gateway.currentUser?.id;
    if (uid == null || _disposed) return;

    final List<Cat> aliveCats = await (_db.select(
      _db.cats,
    )..where((Cats c) => c.deletedAt.isNull())).get();
    final Set<String> aliveIds = aliveCats.map((Cat c) => c.id).toSet();
    final List<CatCloudMetaData> metas = await (_db.select(
      _db.catCloudMeta,
    )..where((CatCloudMeta m) => m.syncedToCloud.equals(true))).get();
    final Set<String> topicCatIds = <String>{
      for (final CatCloudMetaData m in metas)
        if (aliveIds.contains(m.catId)) m.catId,
    };

    try {
      await _gateway.syncRealtimeTopics(
        userId: uid,
        catIds: topicCatIds,
        onEvent: _onRealtimeEvent,
        onConnectionChanged: (bool connected) {
          if (!_disposed && _state.realtimeConnected != connected) {
            _emitState(_state.copyWith(realtimeConnected: connected));
          }
        },
      );
    } catch (_) {
      // Realtime 连接失败不影响主同步，下次恢复时自动重连。
    }
  }

  void _onRealtimeEvent(
    String topic,
    String event,
    Map<String, dynamic> payload,
  ) {
    if (_disposed || !isSignedIn) return;
    // Supabase Realtime broadcast 可能将实际数据放在 payload['payload'] 或顶层
    final Object? inner = payload['payload'];
    final Map<String, dynamic> data = inner is Map<String, dynamic>
        ? inner
        : payload;
    final String? actor = data['actor'] as String?;

    if (event == 'cat_sync' && actor != null && actor == currentUserId) {
      // 忽略本设备刚刚自己推送引发的广播回声，节省一次无意义的拉取
      return;
    }

    if (event == 'invite_sync' ||
        event == 'member_sync' ||
        event == 'membership_sync') {
      _sharingEventController.add('$topic:$event');
    }

    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 250), () {
      if (!_disposed && isSignedIn && !_awaitingLocalMergeDecision) {
        unawaited(syncNow());
      }
    });
  }

  Gender _parseGender(String value) {
    for (final Gender g in Gender.values) {
      if (g.name == value) return g;
    }
    return Gender.unknown;
  }

  Future<void> _deletePhotosBestEffort(Set<String> paths) async {
    for (final String path in paths) {
      try {
        await _photos.delete(path);
      } catch (_) {
        // 清理失败不阻断同步，后续启动孤儿扫描会重试。
      }
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _debounceTimer?.cancel();
    _retryTimer?.cancel();
    await _outboxSub?.cancel();
    await _authSub?.cancel();
    await _gateway.disconnectRealtime();
    await _stateController.close();
    await _sharingEventController.close();
  }
}

class _AvatarDownloadTask {
  const _AvatarDownloadTask({
    required this.catId,
    required this.version,
    required this.existingLocalPath,
    required this.verifyOnlyIfMissing,
  });

  final String catId;
  final String version;
  final String? existingLocalPath;
  final bool verifyOnlyIfMissing;
}

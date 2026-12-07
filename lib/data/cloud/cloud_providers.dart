import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../providers.dart';
import 'cloud_gateway.dart';
import 'cloud_models.dart';
import 'sync_engine.dart';

/// 云端网关提供器；单测可 override 为 FakeCloudGateway。
final Provider<CloudGateway> cloudGatewayProvider = Provider<CloudGateway>(
  (Ref ref) => createDefaultCloudGateway(),
);

/// 当前登录态流（初始值即刻可读，避免首屏闪烁）。
final StreamProvider<AuthUserSummary?> authUserProvider =
    StreamProvider<AuthUserSummary?>((Ref ref) async* {
      final CloudGateway gateway = ref.watch(cloudGatewayProvider);
      yield gateway.currentUser;
      yield* gateway.authStateChanges;
    });

/// 全局离线优先云同步引擎。
final Provider<SyncEngine> syncEngineProvider = Provider<SyncEngine>((Ref ref) {
  final SyncEngine engine = SyncEngine(
    db: ref.watch(databaseProvider),
    gateway: ref.watch(cloudGatewayProvider),
    photos: ref.watch(photoStoreProvider),
  );
  ref.onDispose(() {
    engine.dispose();
  });
  return engine;
});

/// 实时同步状态流（待同步数、最后同步时间、连接状态、待处理邀请数）。
///
/// 未登录游客模式下直接返回 `SyncStatus.guest`，不提前触发本地数据库或同步引擎初始化。
final StreamProvider<SyncUiState> syncUiStateProvider =
    StreamProvider<SyncUiState>((Ref ref) async* {
      final AuthUserSummary? user = ref.watch(authUserProvider).value;
      if (user == null) {
        yield const SyncUiState(status: SyncStatus.guest);
        return;
      }
      final SyncEngine engine = ref.watch(syncEngineProvider);
      yield engine.state;
      yield* engine.stateStream;
    });

/// 实时共享/邀请事件流（触发共享总览与待处理邀请列表自动刷新）。
final StreamProvider<int> sharingRefreshTickProvider = StreamProvider<int>((
  Ref ref,
) async* {
  final SyncEngine engine = ref.watch(syncEngineProvider);
  int tick = 0;
  yield tick;
  await for (final String _ in engine.sharingEvents) {
    yield ++tick;
  }
});

/// 根据 userId 读取本地缓存的用户昵称与预设头像（支持离线显示录入人）。
final cachedProfileProvider = StreamProvider.autoDispose
    .family<CachedProfile?, String>((Ref ref, String userId) {
      final AppDatabase db = ref.watch(databaseProvider);
      return (db.select(
        db.cachedProfiles,
      )..where((CachedProfiles p) => p.userId.equals(userId))).watchSingleOrNull();
    });

/// 当前登录用户的个人档案快照。
final Provider<CachedProfile?> currentUserProfileProvider =
    Provider<CachedProfile?>((Ref ref) {
      final AuthUserSummary? user = ref.watch(authUserProvider).value;
      if (user == null) return null;
      return ref.watch(cachedProfileProvider(user.id)).value;
    });

/// 单只猫的云端元数据（唯一短码 `shareCode`、当前用户在猫里的角色 `owner/admin`）。
final catCloudMetaProvider = StreamProvider.autoDispose
    .family<CatCloudMetaData?, String>((Ref ref, String catId) {
      final AppDatabase db = ref.watch(databaseProvider);
      return (db.select(
        db.catCloudMeta,
      )..where((CatCloudMeta m) => m.catId.equals(catId))).watchSingleOrNull();
    });

/// 单只猫本地缓存的共同管理成员列表。
final catMembersCacheProvider = StreamProvider.autoDispose
    .family<List<CatMembersCacheData>, String>((Ref ref, String catId) {
      final AppDatabase db = ref.watch(databaseProvider);
      return (db.select(
        db.catMembersCache,
      )..where((CatMembersCache m) => m.catId.equals(catId))
        ..orderBy(<OrderClauseGenerator<CatMembersCache>>[
          (CatMembersCache m) => OrderingTerm.asc(m.joinedAt),
        ])).watch();
    });

/// 当前登录用户收到的待处理定向邀请列表。
final incomingInvitesProvider =
    FutureProvider.autoDispose<List<IncomingInviteInfo>>((Ref ref) async {
      final AuthUserSummary? user = ref.watch(authUserProvider).value;
      if (user == null) return const <IncomingInviteInfo>[];
      ref.watch(sharingRefreshTickProvider);
      return ref.watch(cloudGatewayProvider).getMyIncomingInvites();
    });

/// 单只猫的完整共同管理总览（成员、有效邀请码、待处理定向邀请）。
final catSharingOverviewProvider = FutureProvider.autoDispose
    .family<CatSharingOverview, String>((Ref ref, String catId) async {
      ref.watch(sharingRefreshTickProvider);
      return ref.watch(cloudGatewayProvider).getCatSharingOverview(catId);
    });

import 'dart:async';
import 'dart:typed_data';

import 'package:cat_app/data/cloud/cloud_gateway.dart';
import 'package:cat_app/data/cloud/cloud_models.dart';

class FakeCloudGateway implements CloudGateway {
  FakeCloudGateway({AuthUserSummary? initialUser})
    : _currentUser = initialUser;

  final StreamController<AuthUserSummary?> _authController =
      StreamController<AuthUserSummary?>.broadcast();

  AuthUserSummary? _currentUser;

  final List<String> pushLog = <String>[];
  final Map<String, RemoteCatRow> remoteCats = <String, RemoteCatRow>{};
  final Map<String, Uint8List> remoteAvatars = <String, Uint8List>{};
  final Map<String, RemoteRecordRow> remoteRecords =
      <String, RemoteRecordRow>{};
  final Map<String, RemoteReminderRuleRow> remoteRules =
      <String, RemoteReminderRuleRow>{};
  final List<RemoteCatMemberRow> remoteMembers = <RemoteCatMemberRow>[];
  final Map<String, UserProfile> remoteProfiles = <String, UserProfile>{};
  final List<IncomingInviteInfo> incomingInvites = <IncomingInviteInfo>[];
  CatSharingOverview? sharingOverview;

  int pullCallCount = 0;
  Map<String, String>? lastPullCursors;
  int avatarUploadCount = 0;
  int avatarDownloadCount = 0;
  int avatarDeleteCount = 0;
  bool failNextPull = false;
  int createdInviteCodeCount = 0;
  int createdDirectInviteCount = 0;
  String? lastDirectInviteIdentifier;
  String? lastSignInIdentifier;
  String? lastLeftCatId;
  bool realtimeDisconnected = false;
  Set<String> subscribedTopics = <String>{};
  RealtimeSyncEventCallback? _realtimeCallback;
  void Function(bool connected)? _connectionCallback;

  String nextServerNow = '2026-12-07T04:00:00Z';

  @override
  bool get isAvailable => true;

  @override
  AuthUserSummary? get currentUser => _currentUser;

  @override
  Stream<AuthUserSummary?> get authStateChanges => _authController.stream;

  void setUser(AuthUserSummary? user) {
    _currentUser = user;
    _authController.add(user);
  }

  void emitRealtimeEvent(
    String topic,
    String event,
    Map<String, dynamic> payload,
  ) {
    _realtimeCallback?.call(topic, event, payload);
  }

  @override
  Future<AuthUserSummary> signUp({
    required String email,
    required String username,
    required String password,
    required String displayName,
    required String avatarKey,
  }) async {
    final AuthUserSummary user = AuthUserSummary(
      id: 'user-$username',
      email: email,
    );
    remoteProfiles[user.id] = UserProfile(
      id: user.id,
      username: username,
      displayName: displayName,
      avatarKey: avatarKey,
    );
    setUser(user);
    return user;
  }

  @override
  Future<AuthUserSummary> signInWithIdentifier({
    required String identifier,
    required String password,
  }) async {
    lastSignInIdentifier = identifier;
    final AuthUserSummary user = AuthUserSummary(
      id: 'user-login-1',
      email: identifier.contains('@') ? identifier : '$identifier@example.com',
    );
    remoteProfiles[user.id] = UserProfile(
      id: user.id,
      username: identifier.contains('@') ? 'catlover' : identifier,
      displayName: '测试铲屎官',
      avatarKey: 'ginger_cat',
    );
    setUser(user);
    return user;
  }

  @override
  Future<void> sendPasswordResetOtp(String email) async {}

  @override
  Future<void> verifyPasswordResetOtp({
    required String email,
    required String token,
  }) async {}

  @override
  Future<void> updatePassword(String newPassword) async {}

  @override
  Future<void> signOut() async {
    await disconnectRealtime();
    setUser(null);
  }

  @override
  Future<UserProfile> updateMyProfile({
    required String displayName,
    required String avatarKey,
  }) async {
    final String uid = _currentUser!.id;
    final UserProfile updated = UserProfile(
      id: uid,
      username: remoteProfiles[uid]?.username ?? 'tester',
      displayName: displayName,
      avatarKey: avatarKey,
    );
    remoteProfiles[uid] = updated;
    return updated;
  }

  @override
  Future<RemoteCatRow> upsertCat({
    required String id,
    required String name,
    required int? birthday,
    required String gender,
    required String? breed,
    required bool isNeutered,
    required int? adoptedAt,
    required int themeColorIndex,
    required int createdAt,
    required int updatedAt,
    required int? deletedAt,
    String? avatarVersion,
    bool updateAvatar = false,
  }) async {
    pushLog.add('cat:$id');
    final RemoteCatRow? existing = remoteCats[id];
    final RemoteCatRow saved = RemoteCatRow(
      id: id,
      shareCode: existing?.shareCode ?? 'CAT-A7K9M2P4',
      ownerId: existing?.ownerId ?? (_currentUser?.id ?? 'owner-1'),
      myRole: existing?.myRole ?? CatRole.owner,
      name: name,
      birthday: birthday,
      gender: gender,
      breed: breed,
      isNeutered: isNeutered,
      adoptedAt: adoptedAt,
      themeColorIndex: themeColorIndex,
      avatarVersion: updateAvatar ? avatarVersion : existing?.avatarVersion,
      createdAt: createdAt,
      updatedAt: updatedAt,
      deletedAt: deletedAt,
    );
    remoteCats[id] = saved;
    return saved;
  }

  @override
  Future<void> uploadCatAvatar({
    required String catId,
    required Uint8List bytes,
  }) async {
    avatarUploadCount++;
    remoteAvatars[catId] = Uint8List.fromList(bytes);
  }

  @override
  Future<Uint8List?> downloadCatAvatar(
    String catId, {
    String? cacheNonce,
  }) async {
    avatarDownloadCount++;
    final Uint8List? bytes = remoteAvatars[catId];
    return bytes == null ? null : Uint8List.fromList(bytes);
  }

  @override
  Future<void> deleteCatAvatar(String catId) async {
    avatarDeleteCount++;
    remoteAvatars.remove(catId);
  }

  @override
  Future<RemoteRecordRow> upsertRecord({
    required String id,
    required String catId,
    required String type,
    required int occurredAt,
    required double? numValue,
    required String? textValue,
    required String? extraJson,
    required int createdAt,
    required int updatedAt,
    required int? deletedAt,
  }) async {
    pushLog.add('record:$id');
    final RemoteRecordRow saved = RemoteRecordRow(
      id: id,
      catId: catId,
      type: type,
      occurredAt: occurredAt,
      numValue: numValue,
      textValue: textValue,
      extraJson: extraJson,
      createdBy: _currentUser?.id,
      createdAt: createdAt,
      updatedAt: updatedAt,
      deletedAt: deletedAt,
    );
    remoteRecords[id] = saved;
    return saved;
  }

  @override
  Future<RemoteReminderRuleRow> upsertReminderRule({
    required String id,
    required String catId,
    required String recordType,
    required int intervalDays,
    required int advanceDays,
    required bool enabled,
    required int createdAt,
    required int updatedAt,
    required int? deletedAt,
  }) async {
    pushLog.add('reminder_rule:$id');
    // 模拟云端按 (catId, recordType) 收敛已有权威 UUID
    RemoteReminderRuleRow? existingByKey;
    if (deletedAt == null) {
      for (final RemoteReminderRuleRow row in remoteRules.values) {
        if (row.catId == catId &&
            row.recordType == recordType &&
            row.deletedAt == null) {
          existingByKey = row;
          break;
        }
      }
    }
    final String canonicalId = existingByKey?.id ?? id;
    final RemoteReminderRuleRow saved = RemoteReminderRuleRow(
      id: canonicalId,
      catId: catId,
      recordType: recordType,
      intervalDays: intervalDays,
      advanceDays: advanceDays,
      enabled: enabled,
      createdAt: existingByKey?.createdAt ?? createdAt,
      updatedAt: updatedAt,
      deletedAt: deletedAt,
    );
    remoteRules[canonicalId] = saved;
    return saved;
  }

  @override
  Future<SyncBundle> pullSyncBundle(Map<String, String> catCursors) async {
    pullCallCount++;
    lastPullCursors = Map<String, String>.from(catCursors);
    if (failNextPull) {
      failNextPull = false;
      throw StateError('网络同步失败');
    }
    return SyncBundle(
      serverNow: nextServerNow,
      myProfile: _currentUser == null ? null : remoteProfiles[_currentUser!.id],
      cats: remoteCats.values.toList(growable: false),
      catMembers: List<RemoteCatMemberRow>.of(remoteMembers),
      profiles: remoteProfiles.values.toList(growable: false),
      records: remoteRecords.values.toList(growable: false),
      reminderRules: remoteRules.values.toList(growable: false),
      incomingInvitesCount: incomingInvites.length,
    );
  }

  @override
  Future<CatInviteCodeInfo> createInviteCode({
    required String catId,
    int expiresHours = 24,
    int maxUses = 1,
  }) async {
    createdInviteCodeCount++;
    return CatInviteCodeInfo(
      id: 'inv-$createdInviteCodeCount',
      code: 'K7M9P2X4',
      createdBy: _currentUser?.id ?? 'owner-1',
      creatorDisplayName: '橘猫铲屎官',
      maxUses: maxUses,
      usedCount: 0,
      expiresAt: DateTime(2026, 12, 8),
      createdAt: DateTime(2026, 12, 7),
    );
  }

  @override
  Future<void> revokeInviteCode(String inviteId) async {}

  @override
  Future<RedeemInviteResult> redeemInviteCode(String code) async =>
      const RedeemInviteResult(
        catId: 'shared-cat-1',
        catName: '橘座',
        shareCode: 'CAT-A7K9M2P4',
        alreadyMember: false,
      );

  @override
  Future<void> createDirectInvite({
    required String catId,
    required String identifier,
  }) async {
    createdDirectInviteCount++;
    lastDirectInviteIdentifier = identifier;
  }

  @override
  Future<void> respondDirectInvite({
    required String inviteId,
    required bool accept,
  }) async {}

  @override
  Future<void> revokeDirectInvite(String inviteId) async {}

  @override
  Future<void> leaveCat(String catId) async {
    lastLeftCatId = catId;
    remoteCats.remove(catId);
  }

  @override
  Future<void> removeCatMember({
    required String catId,
    required String targetUserId,
  }) async {}

  @override
  Future<void> transferCatOwnership({
    required String catId,
    required String newOwnerId,
  }) async {}

  @override
  Future<List<IncomingInviteInfo>> getMyIncomingInvites() async =>
      List<IncomingInviteInfo>.of(incomingInvites);

  @override
  Future<CatSharingOverview> getCatSharingOverview(String catId) async =>
      sharingOverview!;

  @override
  Future<void> syncRealtimeTopics({
    required String userId,
    required Set<String> catIds,
    required RealtimeSyncEventCallback onEvent,
    required void Function(bool connected) onConnectionChanged,
  }) async {
    realtimeDisconnected = false;
    subscribedTopics = <String>{
      'user:$userId',
      for (final String c in catIds) 'cat:$c',
    };
    _realtimeCallback = onEvent;
    _connectionCallback = onConnectionChanged;
    _connectionCallback?.call(true);
  }

  @override
  Future<void> disconnectRealtime() async {
    realtimeDisconnected = true;
    subscribedTopics = <String>{};
    _connectionCallback?.call(false);
  }

  Future<void> close() async {
    await _authController.close();
  }
}

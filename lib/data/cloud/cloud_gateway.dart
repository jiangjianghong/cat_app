import 'dart:async';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud_error_mapper.dart';
import 'cloud_models.dart';
import 'supabase_config.dart';

typedef RealtimeSyncEventCallback =
    void Function(String topic, String event, Map<String, dynamic> payload);

/// 抽象云端网关接口，便于单测使用内存 Fake 实现而不依赖真实网络。
abstract interface class CloudGateway {
  bool get isAvailable;

  AuthUserSummary? get currentUser;

  Stream<AuthUserSummary?> get authStateChanges;

  Future<AuthUserSummary> signUp({
    required String email,
    required String username,
    required String password,
    required String displayName,
    required String avatarKey,
  });

  Future<AuthUserSummary> signInWithIdentifier({
    required String identifier,
    required String password,
  });

  Future<void> sendPasswordResetOtp(String email);

  Future<void> verifyPasswordResetOtp({
    required String email,
    required String token,
  });

  Future<void> updatePassword(String newPassword);

  Future<void> signOut();

  Future<UserProfile> updateMyProfile({
    required String displayName,
    required String avatarKey,
  });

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
  });

  Future<void> uploadCatAvatar({
    required String catId,
    required Uint8List bytes,
  });

  Future<Uint8List?> downloadCatAvatar(String catId, {String? cacheNonce});

  Future<void> deleteCatAvatar(String catId);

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
  });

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
  });

  Future<SyncBundle> pullSyncBundle(Map<String, String> catCursors);

  Future<CatInviteCodeInfo> createInviteCode({
    required String catId,
    int expiresHours = 24,
    int maxUses = 1,
  });

  Future<void> revokeInviteCode(String inviteId);

  Future<RedeemInviteResult> redeemInviteCode(String code);

  Future<void> createDirectInvite({
    required String catId,
    required String identifier,
  });

  Future<void> respondDirectInvite({
    required String inviteId,
    required bool accept,
  });

  Future<void> revokeDirectInvite(String inviteId);

  Future<void> leaveCat(String catId);

  Future<void> removeCatMember({
    required String catId,
    required String targetUserId,
  });

  Future<void> transferCatOwnership({
    required String catId,
    required String newOwnerId,
  });

  Future<List<IncomingInviteInfo>> getMyIncomingInvites();

  Future<CatSharingOverview> getCatSharingOverview(String catId);

  Future<void> syncRealtimeTopics({
    required String userId,
    required Set<String> catIds,
    required RealtimeSyncEventCallback onEvent,
    required void Function(bool connected) onConnectionChanged,
  });

  Future<void> disconnectRealtime();
}

/// 当 Supabase 未初始化（例如离线单测或未配置环境）时的安全降级实现。
class OfflineNoopCloudGateway implements CloudGateway {
  const OfflineNoopCloudGateway();

  @override
  bool get isAvailable => false;

  @override
  AuthUserSummary? get currentUser => null;

  @override
  Stream<AuthUserSummary?> get authStateChanges =>
      const Stream<AuthUserSummary?>.empty();

  Never _unavailable() =>
      throw const CloudActionException('云服务尚未初始化，请检查网络后重启应用');

  @override
  Future<AuthUserSummary> signUp({
    required String email,
    required String username,
    required String password,
    required String displayName,
    required String avatarKey,
  }) async => _unavailable();

  @override
  Future<AuthUserSummary> signInWithIdentifier({
    required String identifier,
    required String password,
  }) async => _unavailable();

  @override
  Future<void> sendPasswordResetOtp(String email) async => _unavailable();

  @override
  Future<void> verifyPasswordResetOtp({
    required String email,
    required String token,
  }) async => _unavailable();

  @override
  Future<void> updatePassword(String newPassword) async => _unavailable();

  @override
  Future<void> signOut() async {}

  @override
  Future<UserProfile> updateMyProfile({
    required String displayName,
    required String avatarKey,
  }) async => _unavailable();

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
  }) async => _unavailable();

  @override
  Future<void> uploadCatAvatar({
    required String catId,
    required Uint8List bytes,
  }) async => _unavailable();

  @override
  Future<Uint8List?> downloadCatAvatar(
    String catId, {
    String? cacheNonce,
  }) async => _unavailable();

  @override
  Future<void> deleteCatAvatar(String catId) async => _unavailable();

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
  }) async => _unavailable();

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
  }) async => _unavailable();

  @override
  Future<SyncBundle> pullSyncBundle(Map<String, String> catCursors) async =>
      _unavailable();

  @override
  Future<CatInviteCodeInfo> createInviteCode({
    required String catId,
    int expiresHours = 24,
    int maxUses = 1,
  }) async => _unavailable();

  @override
  Future<void> revokeInviteCode(String inviteId) async => _unavailable();

  @override
  Future<RedeemInviteResult> redeemInviteCode(String code) async =>
      _unavailable();

  @override
  Future<void> createDirectInvite({
    required String catId,
    required String identifier,
  }) async => _unavailable();

  @override
  Future<void> respondDirectInvite({
    required String inviteId,
    required bool accept,
  }) async => _unavailable();

  @override
  Future<void> revokeDirectInvite(String inviteId) async => _unavailable();

  @override
  Future<void> leaveCat(String catId) async => _unavailable();

  @override
  Future<void> removeCatMember({
    required String catId,
    required String targetUserId,
  }) async => _unavailable();

  @override
  Future<void> transferCatOwnership({
    required String catId,
    required String newOwnerId,
  }) async => _unavailable();

  @override
  Future<List<IncomingInviteInfo>> getMyIncomingInvites() async =>
      const <IncomingInviteInfo>[];

  @override
  Future<CatSharingOverview> getCatSharingOverview(String catId) async =>
      _unavailable();

  @override
  Future<void> syncRealtimeTopics({
    required String userId,
    required Set<String> catIds,
    required RealtimeSyncEventCallback onEvent,
    required void Function(bool connected) onConnectionChanged,
  }) async {}

  @override
  Future<void> disconnectRealtime() async {}
}

class SupabaseCloudGateway implements CloudGateway {
  SupabaseCloudGateway(this._client);

  final SupabaseClient _client;
  final Map<String, RealtimeChannel> _channels = <String, RealtimeChannel>{};

  @override
  bool get isAvailable => true;

  @override
  AuthUserSummary? get currentUser {
    final User? user = _client.auth.currentUser;
    if (user == null) return null;
    return AuthUserSummary(id: user.id, email: user.email ?? '');
  }

  @override
  Stream<AuthUserSummary?> get authStateChanges =>
      _client.auth.onAuthStateChange.map((AuthState state) {
        final User? user = state.session?.user;
        if (user == null) return null;
        return AuthUserSummary(id: user.id, email: user.email ?? '');
      });

  @override
  Future<AuthUserSummary> signUp({
    required String email,
    required String username,
    required String password,
    required String displayName,
    required String avatarKey,
  }) async {
    try {
      final AuthResponse res = await _client.auth.signUp(
        email: email.trim().toLowerCase(),
        password: password,
        data: <String, dynamic>{
          'username': username.trim(),
          'display_name': displayName.trim(),
          'avatar_key': avatarKey.trim(),
        },
      );
      final User? user = res.user;
      if (user == null) {
        throw const CloudActionException('注册未能建立会话，请稍后重试');
      }
      if (res.session == null) {
        // 若后台重新开启了邮箱验证，给出清晰提示而非崩溃
        throw const CloudActionException(
          '注册成功，请先前往邮箱完成验证后再登录',
          code: 'EMAIL_NOT_CONFIRMED',
        );
      }
      return AuthUserSummary(id: user.id, email: user.email ?? email.trim());
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<AuthUserSummary> signInWithIdentifier({
    required String identifier,
    required String password,
  }) async {
    final String trimmed = identifier.trim();
    try {
      if (trimmed.contains('@')) {
        final AuthResponse res = await _client.auth.signInWithPassword(
          email: trimmed.toLowerCase(),
          password: password,
        );
        final User? user = res.user;
        if (user == null) {
          throw const CloudActionException('账号或密码错误');
        }
        return AuthUserSummary(id: user.id, email: user.email ?? trimmed);
      }

      // 用户名登录走 Edge Function，服务端解析邮箱并校验密码，避免邮箱枚举泄露
      final FunctionResponse res = await _client.functions.invoke(
        'login-with-identifier',
        body: <String, dynamic>{
          'identifier': trimmed,
          'password': password,
        },
      );
      final Object? data = res.data;
      if (res.status != 200 || data is! Map) {
        final String? msg = data is Map ? data['message'] as String? : null;
        throw CloudActionException(msg ?? '账号或密码错误');
      }
      final String? refreshToken = data['refresh_token'] as String?;
      final String? accessToken = data['access_token'] as String?;
      if (refreshToken == null || refreshToken.isEmpty) {
        throw const CloudActionException('账号或密码错误');
      }
      final AuthResponse authRes = await _client.auth.setSession(
        refreshToken,
        accessToken: accessToken,
      );
      final User? user = authRes.user ?? _client.auth.currentUser;
      if (user == null) {
        throw const CloudActionException('登录会话建立失败，请重试');
      }
      return AuthUserSummary(id: user.id, email: user.email ?? '');
    } catch (error) {
      if (error is CloudActionException) rethrow;
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<void> sendPasswordResetOtp(String email) async {
    try {
      await _client.auth.resetPasswordForEmail(email.trim().toLowerCase());
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<void> verifyPasswordResetOtp({
    required String email,
    required String token,
  }) async {
    try {
      await _client.auth.verifyOTP(
        email: email.trim().toLowerCase(),
        token: token.trim(),
        type: OtpType.recovery,
      );
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<void> updatePassword(String newPassword) async {
    try {
      await _client.auth.updateUser(UserAttributes(password: newPassword));
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<void> signOut() async {
    await disconnectRealtime();
    try {
      await _client.auth.signOut();
    } catch (_) {
      // 离线退出时本地仍需要清理会话，不因远端注销失败阻塞。
      await _client.auth.signOut(scope: SignOutScope.local);
    }
  }

  @override
  Future<UserProfile> updateMyProfile({
    required String displayName,
    required String avatarKey,
  }) async {
    try {
      final dynamic raw = await _client.rpc<dynamic>(
        'update_my_profile',
        params: <String, dynamic>{
          'p_display_name': displayName.trim(),
          'p_avatar_key': avatarKey.trim(),
        },
      );
      return UserProfile.fromJson(Map<String, dynamic>.from(raw as Map));
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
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
    try {
      final dynamic raw = await _client.rpc<dynamic>(
        'upsert_cat',
        params: <String, dynamic>{
          'p_id': id,
          'p_name': name,
          'p_birthday': birthday,
          'p_gender': gender,
          'p_breed': breed,
          'p_is_neutered': isNeutered,
          'p_adopted_at': adoptedAt,
          'p_theme_color_index': themeColorIndex,
          'p_created_at': createdAt,
          'p_updated_at': updatedAt,
          'p_deleted_at': deletedAt,
          'p_avatar_version': avatarVersion,
          'p_update_avatar': updateAvatar,
        },
      );
      final Map<String, dynamic> map = Map<String, dynamic>.from(raw as Map);
      map['my_role'] ??=
          map['owner_id'] == _client.auth.currentUser?.id ? 'owner' : 'admin';
      return RemoteCatRow.fromJson(map);
    } catch (error) {
      throw CloudActionException(
        mapCloudErrorMessage(error),
        permanent: isPermanentSyncError(error),
      );
    }
  }

  static const String _catAvatarBucket = 'cat-avatars';

  static String _catAvatarObjectPath(String catId) => '$catId/avatar.jpg';

  static bool _isStorageNotFound(Object error) {
    if (error is StorageException) {
      final String code = (error.statusCode ?? '').trim();
      final String msg = error.message.toLowerCase();
      return code == '404' ||
          code == '400' ||
          msg.contains('not found') ||
          msg.contains('no such object');
    }
    return false;
  }

  @override
  Future<void> uploadCatAvatar({
    required String catId,
    required Uint8List bytes,
  }) async {
    try {
      await _client.storage
          .from(_catAvatarBucket)
          .uploadBinary(
            _catAvatarObjectPath(catId),
            bytes,
            fileOptions: const FileOptions(
              contentType: 'image/jpeg',
              upsert: true,
              cacheControl: '3600',
            ),
          );
    } catch (error) {
      throw CloudActionException(
        mapCloudErrorMessage(error),
        permanent: isPermanentSyncError(error),
      );
    }
  }

  @override
  Future<Uint8List?> downloadCatAvatar(
    String catId, {
    String? cacheNonce,
  }) async {
    try {
      return await _client.storage
          .from(_catAvatarBucket)
          .download(
            _catAvatarObjectPath(catId),
            cacheNonce: cacheNonce,
          );
    } catch (error) {
      if (_isStorageNotFound(error)) return null;
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<void> deleteCatAvatar(String catId) async {
    try {
      await _client.storage
          .from(_catAvatarBucket)
          .remove(<String>[_catAvatarObjectPath(catId)]);
    } catch (error) {
      if (_isStorageNotFound(error)) return;
      throw CloudActionException(mapCloudErrorMessage(error));
    }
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
    try {
      final dynamic raw = await _client.rpc<dynamic>(
        'upsert_record',
        params: <String, dynamic>{
          'p_id': id,
          'p_cat_id': catId,
          'p_type': type,
          'p_occurred_at': occurredAt,
          'p_num_value': numValue,
          'p_text_value': textValue,
          'p_extra_json': extraJson,
          'p_created_at': createdAt,
          'p_updated_at': updatedAt,
          'p_deleted_at': deletedAt,
        },
      );
      return RemoteRecordRow.fromJson(Map<String, dynamic>.from(raw as Map));
    } catch (error) {
      throw CloudActionException(
        mapCloudErrorMessage(error),
        permanent: isPermanentSyncError(error),
      );
    }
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
    try {
      final dynamic raw = await _client.rpc<dynamic>(
        'upsert_reminder_rule',
        params: <String, dynamic>{
          'p_id': id,
          'p_cat_id': catId,
          'p_record_type': recordType,
          'p_interval_days': intervalDays,
          'p_advance_days': advanceDays,
          'p_enabled': enabled,
          'p_created_at': createdAt,
          'p_updated_at': updatedAt,
          'p_deleted_at': deletedAt,
        },
      );
      return RemoteReminderRuleRow.fromJson(
        Map<String, dynamic>.from(raw as Map),
      );
    } catch (error) {
      throw CloudActionException(
        mapCloudErrorMessage(error),
        permanent: isPermanentSyncError(error),
      );
    }
  }

  @override
  Future<SyncBundle> pullSyncBundle(Map<String, String> catCursors) async {
    try {
      final dynamic raw = await _client.rpc<dynamic>(
        'pull_sync_bundle',
        params: <String, dynamic>{'p_cat_cursors': catCursors},
      );
      return SyncBundle.fromJson(Map<String, dynamic>.from(raw as Map));
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<CatInviteCodeInfo> createInviteCode({
    required String catId,
    int expiresHours = 24,
    int maxUses = 1,
  }) async {
    try {
      final dynamic raw = await _client.rpc<dynamic>(
        'create_cat_invite_code',
        params: <String, dynamic>{
          'p_cat_id': catId,
          'p_expires_hours': expiresHours,
          'p_max_uses': maxUses,
        },
      );
      return CatInviteCodeInfo.fromJson(Map<String, dynamic>.from(raw as Map));
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<void> revokeInviteCode(String inviteId) async {
    try {
      await _client.rpc<dynamic>(
        'revoke_cat_invite_code',
        params: <String, dynamic>{'p_invite_id': inviteId},
      );
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<RedeemInviteResult> redeemInviteCode(String code) async {
    try {
      final dynamic raw = await _client.rpc<dynamic>(
        'redeem_cat_invite_code',
        params: <String, dynamic>{'p_code': code.trim()},
      );
      return RedeemInviteResult.fromJson(Map<String, dynamic>.from(raw as Map));
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<void> createDirectInvite({
    required String catId,
    required String identifier,
  }) async {
    try {
      await _client.rpc<dynamic>(
        'create_cat_direct_invite',
        params: <String, dynamic>{
          'p_cat_id': catId,
          'p_identifier': identifier.trim(),
        },
      );
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<void> respondDirectInvite({
    required String inviteId,
    required bool accept,
  }) async {
    try {
      await _client.rpc<dynamic>(
        'respond_cat_direct_invite',
        params: <String, dynamic>{
          'p_invite_id': inviteId,
          'p_accept': accept,
        },
      );
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<void> revokeDirectInvite(String inviteId) async {
    try {
      await _client.rpc<dynamic>(
        'revoke_cat_direct_invite',
        params: <String, dynamic>{'p_invite_id': inviteId},
      );
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<void> leaveCat(String catId) async {
    try {
      await _client.rpc<dynamic>(
        'leave_cat',
        params: <String, dynamic>{'p_cat_id': catId},
      );
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<void> removeCatMember({
    required String catId,
    required String targetUserId,
  }) async {
    try {
      await _client.rpc<dynamic>(
        'remove_cat_member',
        params: <String, dynamic>{
          'p_cat_id': catId,
          'p_target_user_id': targetUserId,
        },
      );
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<void> transferCatOwnership({
    required String catId,
    required String newOwnerId,
  }) async {
    try {
      await _client.rpc<dynamic>(
        'transfer_cat_ownership',
        params: <String, dynamic>{
          'p_cat_id': catId,
          'p_new_owner_id': newOwnerId,
        },
      );
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<List<IncomingInviteInfo>> getMyIncomingInvites() async {
    try {
      final dynamic raw = await _client.rpc<dynamic>('get_my_incoming_invites');
      return ((raw as List<dynamic>?) ?? const <dynamic>[])
          .cast<Map<String, dynamic>>()
          .map(IncomingInviteInfo.fromJson)
          .toList(growable: false);
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<CatSharingOverview> getCatSharingOverview(String catId) async {
    try {
      final dynamic raw = await _client.rpc<dynamic>(
        'get_cat_sharing_overview',
        params: <String, dynamic>{'p_cat_id': catId},
      );
      return CatSharingOverview.fromJson(Map<String, dynamic>.from(raw as Map));
    } catch (error) {
      throw CloudActionException(mapCloudErrorMessage(error));
    }
  }

  @override
  Future<void> syncRealtimeTopics({
    required String userId,
    required Set<String> catIds,
    required RealtimeSyncEventCallback onEvent,
    required void Function(bool connected) onConnectionChanged,
  }) async {
    final Set<String> desired = <String>{
      'user:$userId',
      for (final String catId in catIds) 'cat:$catId',
    };

    // 取消不再需要的频道订阅
    final List<String> toRemove = _channels.keys
        .where((String topic) => !desired.contains(topic))
        .toList();
    for (final String topic in toRemove) {
      final RealtimeChannel? ch = _channels.remove(topic);
      if (ch != null) {
        await _client.removeChannel(ch);
      }
    }

    final List<String> toAdd = desired
        .where((String topic) => !_channels.containsKey(topic))
        .toList();
    if (toAdd.isEmpty) {
      onConnectionChanged(_channels.isNotEmpty);
      return;
    }

    // 私有频道鉴权必须先同步当前用户 JWT
    final String? accessToken = _client.auth.currentSession?.accessToken;
    if (accessToken == null || accessToken.isEmpty) {
      onConnectionChanged(false);
      return;
    }
    await _client.realtime.setAuth(accessToken);

    for (final String topic in toAdd) {
      final RealtimeChannel channel = _client.channel(
        topic,
        opts: const RealtimeChannelConfig(private: true),
      );
      final List<String> events = topic.startsWith('user:')
          ? const <String>['membership_sync', 'invite_sync']
          : const <String>['cat_sync', 'member_sync', 'invite_sync'];
      for (final String event in events) {
        channel.onBroadcast(
          event: event,
          callback: (Map<String, dynamic> payload) {
            onEvent(topic, event, payload);
          },
        );
      }
      channel.subscribe((RealtimeSubscribeStatus status, Object? error) {
        if (status == RealtimeSubscribeStatus.subscribed) {
          onConnectionChanged(true);
        } else if (status == RealtimeSubscribeStatus.channelError ||
            status == RealtimeSubscribeStatus.timedOut ||
            status == RealtimeSubscribeStatus.closed) {
          onConnectionChanged(false);
        }
      });
      _channels[topic] = channel;
    }
  }

  @override
  Future<void> disconnectRealtime() async {
    final List<RealtimeChannel> channels = _channels.values.toList();
    _channels.clear();
    for (final RealtimeChannel ch in channels) {
      try {
        await _client.removeChannel(ch);
      } catch (_) {
        // Ignore cleanup errors during sign-out/dispose.
      }
    }
  }
}

CloudGateway createDefaultCloudGateway() {
  final SupabaseClient? client = tryGetSupabaseClient();
  if (client == null) return const OfflineNoopCloudGateway();
  return SupabaseCloudGateway(client);
}

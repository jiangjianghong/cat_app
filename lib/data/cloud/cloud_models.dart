import 'package:flutter/foundation.dart';

enum CatRole {
  owner('owner', '创建者'),
  admin('admin', '共同管理员');

  const CatRole(this.wireValue, this.label);
  final String wireValue;
  final String label;

  static CatRole fromWire(String? value) =>
      value == 'owner' ? CatRole.owner : CatRole.admin;
}

@immutable
class AuthUserSummary {
  const AuthUserSummary({
    required this.id,
    required this.email,
  });

  final String id;
  final String email;

  @override
  bool operator ==(Object other) =>
      other is AuthUserSummary && other.id == id && other.email == email;

  @override
  int get hashCode => Object.hash(id, email);
}

@immutable
class UserProfile {
  const UserProfile({
    required this.id,
    required this.username,
    required this.displayName,
    required this.avatarKey,
  });

  final String id;
  final String username;
  final String displayName;
  final String avatarKey;

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
    id: json['id'] as String,
    username: (json['username'] as String?) ?? '',
    displayName: (json['display_name'] as String?) ?? '',
    avatarKey: (json['avatar_key'] as String?) ?? 'cream_paw',
  );

  UserProfile copyWith({
    String? username,
    String? displayName,
    String? avatarKey,
  }) => UserProfile(
    id: id,
    username: username ?? this.username,
    displayName: displayName ?? this.displayName,
    avatarKey: avatarKey ?? this.avatarKey,
  );
}

@immutable
class CatMemberInfo {
  const CatMemberInfo({
    required this.userId,
    required this.role,
    required this.username,
    required this.displayName,
    required this.avatarKey,
    required this.joinedAt,
  });

  final String userId;
  final CatRole role;
  final String username;
  final String displayName;
  final String avatarKey;
  final DateTime joinedAt;

  factory CatMemberInfo.fromJson(Map<String, dynamic> json) => CatMemberInfo(
    userId: json['user_id'] as String,
    role: CatRole.fromWire(json['role'] as String?),
    username: (json['username'] as String?) ?? '',
    displayName: (json['display_name'] as String?) ?? '',
    avatarKey: (json['avatar_key'] as String?) ?? 'cream_paw',
    joinedAt:
        DateTime.tryParse((json['joined_at'] as String?) ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
  );
}

@immutable
class CatInviteCodeInfo {
  const CatInviteCodeInfo({
    required this.id,
    required this.code,
    required this.createdBy,
    required this.creatorDisplayName,
    required this.maxUses,
    required this.usedCount,
    required this.expiresAt,
    required this.createdAt,
  });

  final String id;
  final String code;
  final String createdBy;
  final String creatorDisplayName;
  final int maxUses;
  final int usedCount;
  final DateTime expiresAt;
  final DateTime createdAt;

  factory CatInviteCodeInfo.fromJson(Map<String, dynamic> json) =>
      CatInviteCodeInfo(
        id: json['id'] as String,
        code: json['code'] as String,
        createdBy: json['created_by'] as String,
        creatorDisplayName: (json['creator_display_name'] as String?) ?? '',
        maxUses: (json['max_uses'] as num?)?.toInt() ?? 1,
        usedCount: (json['used_count'] as num?)?.toInt() ?? 0,
        expiresAt:
            DateTime.tryParse((json['expires_at'] as String?) ?? '') ??
            DateTime.now(),
        createdAt:
            DateTime.tryParse((json['created_at'] as String?) ?? '') ??
            DateTime.now(),
      );
}

@immutable
class CatDirectInviteInfo {
  const CatDirectInviteInfo({
    required this.id,
    required this.inviterId,
    required this.inviterDisplayName,
    required this.inviteeId,
    required this.inviteeUsername,
    required this.inviteeDisplayName,
    required this.inviteeAvatarKey,
    required this.createdAt,
  });

  final String id;
  final String inviterId;
  final String inviterDisplayName;
  final String inviteeId;
  final String inviteeUsername;
  final String inviteeDisplayName;
  final String inviteeAvatarKey;
  final DateTime createdAt;

  factory CatDirectInviteInfo.fromJson(Map<String, dynamic> json) =>
      CatDirectInviteInfo(
        id: json['id'] as String,
        inviterId: json['inviter_id'] as String,
        inviterDisplayName: (json['inviter_display_name'] as String?) ?? '',
        inviteeId: json['invitee_id'] as String,
        inviteeUsername: (json['invitee_username'] as String?) ?? '',
        inviteeDisplayName: (json['invitee_display_name'] as String?) ?? '',
        inviteeAvatarKey:
            (json['invitee_avatar_key'] as String?) ?? 'cream_paw',
        createdAt:
            DateTime.tryParse((json['created_at'] as String?) ?? '') ??
            DateTime.now(),
      );
}

@immutable
class CatSharingOverview {
  const CatSharingOverview({
    required this.catId,
    required this.shareCode,
    required this.ownerId,
    required this.myRole,
    required this.members,
    required this.activeInviteCodes,
    required this.pendingDirectInvites,
  });

  final String catId;
  final String shareCode;
  final String ownerId;
  final CatRole myRole;
  final List<CatMemberInfo> members;
  final List<CatInviteCodeInfo> activeInviteCodes;
  final List<CatDirectInviteInfo> pendingDirectInvites;

  factory CatSharingOverview.fromJson(Map<String, dynamic> json) =>
      CatSharingOverview(
        catId: json['cat_id'] as String,
        shareCode: (json['share_code'] as String?) ?? '',
        ownerId: (json['owner_id'] as String?) ?? '',
        myRole: CatRole.fromWire(json['my_role'] as String?),
        members: ((json['members'] as List<dynamic>?) ?? const <dynamic>[])
            .cast<Map<String, dynamic>>()
            .map(CatMemberInfo.fromJson)
            .toList(growable: false),
        activeInviteCodes:
            ((json['active_invite_codes'] as List<dynamic>?) ??
                    const <dynamic>[])
                .cast<Map<String, dynamic>>()
                .map(CatInviteCodeInfo.fromJson)
                .toList(growable: false),
        pendingDirectInvites:
            ((json['pending_direct_invites'] as List<dynamic>?) ??
                    const <dynamic>[])
                .cast<Map<String, dynamic>>()
                .map(CatDirectInviteInfo.fromJson)
                .toList(growable: false),
      );
}

@immutable
class IncomingInviteInfo {
  const IncomingInviteInfo({
    required this.id,
    required this.catId,
    required this.catName,
    required this.shareCode,
    required this.themeColorIndex,
    required this.inviterId,
    required this.inviterUsername,
    required this.inviterDisplayName,
    required this.inviterAvatarKey,
    required this.createdAt,
  });

  final String id;
  final String catId;
  final String catName;
  final String shareCode;
  final int themeColorIndex;
  final String inviterId;
  final String inviterUsername;
  final String inviterDisplayName;
  final String inviterAvatarKey;
  final DateTime createdAt;

  factory IncomingInviteInfo.fromJson(Map<String, dynamic> json) =>
      IncomingInviteInfo(
        id: json['id'] as String,
        catId: json['cat_id'] as String,
        catName: (json['cat_name'] as String?) ?? '',
        shareCode: (json['share_code'] as String?) ?? '',
        themeColorIndex: ((json['theme_color_index'] as num?)?.toInt() ?? 0)
            .clamp(0, 5),
        inviterId: json['inviter_id'] as String,
        inviterUsername: (json['inviter_username'] as String?) ?? '',
        inviterDisplayName: (json['inviter_display_name'] as String?) ?? '',
        inviterAvatarKey:
            (json['inviter_avatar_key'] as String?) ?? 'cream_paw',
        createdAt:
            DateTime.tryParse((json['created_at'] as String?) ?? '') ??
            DateTime.now(),
      );
}

@immutable
class RedeemInviteResult {
  const RedeemInviteResult({
    required this.catId,
    required this.catName,
    required this.shareCode,
    required this.alreadyMember,
  });

  final String catId;
  final String catName;
  final String shareCode;
  final bool alreadyMember;

  factory RedeemInviteResult.fromJson(Map<String, dynamic> json) =>
      RedeemInviteResult(
        catId: json['cat_id'] as String,
        catName: (json['cat_name'] as String?) ?? '',
        shareCode: (json['share_code'] as String?) ?? '',
        alreadyMember: (json['already_member'] as bool?) ?? false,
      );
}

@immutable
class RemoteCatRow {
  const RemoteCatRow({
    required this.id,
    required this.shareCode,
    required this.ownerId,
    required this.myRole,
    required this.name,
    required this.birthday,
    required this.gender,
    required this.breed,
    required this.isNeutered,
    required this.adoptedAt,
    required this.themeColorIndex,
    required this.createdAt,
    required this.updatedAt,
    required this.deletedAt,
    this.avatarVersion,
  });

  final String id;
  final String shareCode;
  final String ownerId;
  final CatRole myRole;
  final String name;
  final int? birthday;
  final String gender;
  final String? breed;
  final bool isNeutered;
  final int? adoptedAt;
  final int themeColorIndex;
  final String? avatarVersion;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;

  factory RemoteCatRow.fromJson(Map<String, dynamic> json) => RemoteCatRow(
    id: json['id'] as String,
    shareCode: (json['share_code'] as String?) ?? '',
    ownerId: (json['owner_id'] as String?) ?? '',
    myRole: CatRole.fromWire(json['my_role'] as String?),
    name: (json['name'] as String?) ?? '',
    birthday: (json['birthday'] as num?)?.toInt(),
    gender: (json['gender'] as String?) ?? 'unknown',
    breed: json['breed'] as String?,
    isNeutered: (json['is_neutered'] as bool?) ?? false,
    adoptedAt: (json['adopted_at'] as num?)?.toInt(),
    themeColorIndex: ((json['theme_color_index'] as num?)?.toInt() ?? 0)
        .clamp(0, 5),
    avatarVersion: json['avatar_version'] as String?,
    createdAt: (json['created_at'] as num).toInt(),
    updatedAt: (json['updated_at'] as num).toInt(),
    deletedAt: (json['deleted_at'] as num?)?.toInt(),
  );
}

@immutable
class RemoteRecordRow {
  const RemoteRecordRow({
    required this.id,
    required this.catId,
    required this.type,
    required this.occurredAt,
    required this.numValue,
    required this.textValue,
    required this.extraJson,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    required this.deletedAt,
  });

  final String id;
  final String catId;
  final String type;
  final int occurredAt;
  final double? numValue;
  final String? textValue;
  final String? extraJson;
  final String? createdBy;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;

  factory RemoteRecordRow.fromJson(Map<String, dynamic> json) =>
      RemoteRecordRow(
        id: json['id'] as String,
        catId: json['cat_id'] as String,
        type: json['type'] as String,
        occurredAt: (json['occurred_at'] as num).toInt(),
        numValue: (json['num_value'] as num?)?.toDouble(),
        textValue: json['text_value'] as String?,
        extraJson: json['extra_json'] as String?,
        createdBy: json['created_by'] as String?,
        createdAt: (json['created_at'] as num).toInt(),
        updatedAt: (json['updated_at'] as num).toInt(),
        deletedAt: (json['deleted_at'] as num?)?.toInt(),
      );
}

@immutable
class RemoteReminderRuleRow {
  const RemoteReminderRuleRow({
    required this.id,
    required this.catId,
    required this.recordType,
    required this.intervalDays,
    required this.advanceDays,
    required this.enabled,
    required this.createdAt,
    required this.updatedAt,
    required this.deletedAt,
  });

  final String id;
  final String catId;
  final String recordType;
  final int intervalDays;
  final int advanceDays;
  final bool enabled;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;

  factory RemoteReminderRuleRow.fromJson(Map<String, dynamic> json) =>
      RemoteReminderRuleRow(
        id: json['id'] as String,
        catId: json['cat_id'] as String,
        recordType: json['record_type'] as String,
        intervalDays: (json['interval_days'] as num).toInt(),
        advanceDays: (json['advance_days'] as num).toInt(),
        enabled: (json['enabled'] as bool?) ?? true,
        createdAt: (json['created_at'] as num).toInt(),
        updatedAt: (json['updated_at'] as num).toInt(),
        deletedAt: (json['deleted_at'] as num?)?.toInt(),
      );
}

@immutable
class RemoteCatMemberRow {
  const RemoteCatMemberRow({
    required this.catId,
    required this.userId,
    required this.role,
    required this.joinedAt,
  });

  final String catId;
  final String userId;
  final CatRole role;
  final DateTime joinedAt;

  factory RemoteCatMemberRow.fromJson(Map<String, dynamic> json) =>
      RemoteCatMemberRow(
        catId: json['cat_id'] as String,
        userId: json['user_id'] as String,
        role: CatRole.fromWire(json['role'] as String?),
        joinedAt:
            DateTime.tryParse((json['joined_at'] as String?) ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}

@immutable
class SyncBundle {
  const SyncBundle({
    required this.serverNow,
    required this.myProfile,
    required this.cats,
    required this.catMembers,
    required this.profiles,
    required this.records,
    required this.reminderRules,
    required this.incomingInvitesCount,
  });

  final String serverNow;
  final UserProfile? myProfile;
  final List<RemoteCatRow> cats;
  final List<RemoteCatMemberRow> catMembers;
  final List<UserProfile> profiles;
  final List<RemoteRecordRow> records;
  final List<RemoteReminderRuleRow> reminderRules;
  final int incomingInvitesCount;

  factory SyncBundle.fromJson(Map<String, dynamic> json) => SyncBundle(
    serverNow: (json['server_now'] as String?) ?? DateTime.now().toUtc().toIso8601String(),
    myProfile: json['my_profile'] is Map<String, dynamic>
        ? UserProfile.fromJson(json['my_profile'] as Map<String, dynamic>)
        : null,
    cats: ((json['cats'] as List<dynamic>?) ?? const <dynamic>[])
        .cast<Map<String, dynamic>>()
        .map(RemoteCatRow.fromJson)
        .toList(growable: false),
    catMembers: ((json['cat_members'] as List<dynamic>?) ?? const <dynamic>[])
        .cast<Map<String, dynamic>>()
        .map(RemoteCatMemberRow.fromJson)
        .toList(growable: false),
    profiles: ((json['profiles'] as List<dynamic>?) ?? const <dynamic>[])
        .cast<Map<String, dynamic>>()
        .map(UserProfile.fromJson)
        .toList(growable: false),
    records: ((json['records'] as List<dynamic>?) ?? const <dynamic>[])
        .cast<Map<String, dynamic>>()
        .map(RemoteRecordRow.fromJson)
        .toList(growable: false),
    reminderRules:
        ((json['reminder_rules'] as List<dynamic>?) ?? const <dynamic>[])
            .cast<Map<String, dynamic>>()
            .map(RemoteReminderRuleRow.fromJson)
            .toList(growable: false),
    incomingInvitesCount:
        (json['incoming_invites_count'] as num?)?.toInt() ?? 0,
  );
}

enum SyncStatus {
  guest,
  idle,
  syncing,
  synced,
  error,
}

@immutable
class SyncUiState {
  const SyncUiState({
    this.status = SyncStatus.guest,
    this.pendingCount = 0,
    this.incomingInvitesCount = 0,
    this.realtimeConnected = false,
    this.lastSyncedAt,
    this.lastError,
  });

  final SyncStatus status;
  final int pendingCount;
  final int incomingInvitesCount;
  final bool realtimeConnected;
  final DateTime? lastSyncedAt;
  final String? lastError;

  SyncUiState copyWith({
    SyncStatus? status,
    int? pendingCount,
    int? incomingInvitesCount,
    bool? realtimeConnected,
    DateTime? lastSyncedAt,
    String? lastError,
    bool clearError = false,
  }) => SyncUiState(
    status: status ?? this.status,
    pendingCount: pendingCount ?? this.pendingCount,
    incomingInvitesCount: incomingInvitesCount ?? this.incomingInvitesCount,
    realtimeConnected: realtimeConnected ?? this.realtimeConnected,
    lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    lastError: clearError ? null : (lastError ?? this.lastError),
  );
}

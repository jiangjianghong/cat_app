import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme/colors.dart';
import '../../core/widgets/paw_toast.dart';
import '../../data/cloud/account_avatars.dart';
import '../../data/cloud/cloud_error_mapper.dart';
import '../../data/cloud/cloud_models.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/cloud/sync_engine.dart';
import '../../data/db/database.dart';
import '../../data/providers.dart';

class AccountPage extends ConsumerStatefulWidget {
  const AccountPage({super.key});

  @override
  ConsumerState<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends ConsumerState<AccountPage> {
  final TextEditingController _inviteCodeController = TextEditingController();
  bool _redeeming = false;
  bool _signingOut = false;
  String? _respondingInviteId;

  @override
  void dispose() {
    _inviteCodeController.dispose();
    super.dispose();
  }

  Future<void> _redeemInviteCode() async {
    final String code = _inviteCodeController.text.trim();
    if (code.isEmpty || _redeeming) return;
    setState(() => _redeeming = true);
    try {
      final RedeemInviteResult res = await ref
          .read(cloudGatewayProvider)
          .redeemInviteCode(code);
      await ref.read(syncEngineProvider).syncNow();
      ref.read(selectedCatIdProvider.notifier).select(res.catId);
      _inviteCodeController.clear();
      if (mounted) {
        showPawToast(
          context,
          res.alreadyMember
              ? '你已经是「${res.catName}」的共同管理员了'
              : '已加入共同管理「${res.catName}」',
        );
      }
    } catch (error) {
      if (mounted) {
        showPawToast(context, mapCloudErrorMessage(error));
      }
    } finally {
      if (mounted) setState(() => _redeeming = false);
    }
  }

  Future<void> _respondInvite(IncomingInviteInfo invite, bool accept) async {
    if (_respondingInviteId != null) return;
    setState(() => _respondingInviteId = invite.id);
    try {
      await ref
          .read(cloudGatewayProvider)
          .respondDirectInvite(inviteId: invite.id, accept: accept);
      await ref.read(syncEngineProvider).syncNow();
      ref.invalidate(incomingInvitesProvider);
      if (accept) {
        ref.read(selectedCatIdProvider.notifier).select(invite.catId);
      }
      if (mounted) {
        showPawToast(
          context,
          accept ? '已接受邀请，开始共同管理「${invite.catName}」' : '已拒绝邀请',
        );
      }
    } catch (error) {
      if (mounted) {
        showPawToast(context, mapCloudErrorMessage(error));
      }
    } finally {
      if (mounted) setState(() => _respondingInviteId = null);
    }
  }

  Future<void> _editProfile(CachedProfile? profile) async {
    final bool? saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _EditProfileSheet(
        initialDisplayName: profile?.displayName ?? '',
        initialAvatarKey: profile?.avatarKey ?? accountAvatarPresets.first.key,
      ),
    );
    if (saved == true && mounted) {
      await ref.read(syncEngineProvider).syncNow();
      if (mounted) showPawToast(context, '个人资料已更新');
    }
  }

  Future<void> _confirmSignOut() async {
    if (_signingOut) return;
    final SyncEngine sync = ref.read(syncEngineProvider);
    final int pending = await sync.pendingOutboxCount();
    if (!mounted) return;

    if (pending > 0) {
      final String? action = await showDialog<String>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: const Text('还有未同步的改动'),
          content: Text(
            '当前仍有 $pending 条本地改动尚未上传云端。\n退出后将清空本机云端缓存并回到游客模式，建议先同步再退出。',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop('cancel'),
              child: const Text('取消'),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(dialogContext).colorScheme.error,
              ),
              onPressed: () => Navigator.of(dialogContext).pop('discard'),
              child: const Text('放弃改动并退出'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop('sync_then_out'),
              child: const Text('立即同步并退出'),
            ),
          ],
        ),
      );
      if (action == null || action == 'cancel' || !mounted) return;
      setState(() => _signingOut = true);
      try {
        if (action == 'sync_then_out') {
          await sync.syncNow();
          final int left = await sync.pendingOutboxCount();
          if (left > 0 && mounted) {
            showPawToast(context, '仍有 $left 条未上传成功，请检查网络后重试');
            setState(() => _signingOut = false);
            return;
          }
        }
        await sync.signOutAndClearLocalData();
        ref.read(selectedCatIdProvider.notifier).clear();
        if (mounted) {
          showPawToast(context, '已退出登录');
          context.go('/');
        }
      } finally {
        if (mounted) setState(() => _signingOut = false);
      }
      return;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('退出当前账号？'),
        content: const Text(
          '云端数据会安全保留。退出后将清空本机缓存的云端猫咪并回到离线游客模式，下次登录可自动恢复。',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认退出'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _signingOut = true);
    try {
      await sync.signOutAndClearLocalData();
      ref.read(selectedCatIdProvider.notifier).clear();
      if (mounted) {
        showPawToast(context, '已退出登录');
        context.go('/');
      }
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AuthUserSummary? user = ref.watch(authUserProvider).value;
    final CachedProfile? profile = ref.watch(currentUserProfileProvider);
    final SyncUiState syncState =
        ref.watch(syncUiStateProvider).value ?? const SyncUiState();
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);

    return Scaffold(
      appBar: AppBar(
        title: const Text('账号与云同步'),
        leading: IconButton(
          tooltip: '返回',
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/settings');
            }
          },
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: user == null
                ? _buildGuestBody(context, palette)
                : _buildSignedInBody(
                    context,
                    palette,
                    user,
                    profile,
                    syncState,
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildGuestBody(BuildContext context, CreamPalette palette) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: <Widget>[
        Material(
          color: palette.surface,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: <Widget>[
                const AccountAvatarBadge(avatarKey: 'cream_paw', size: 68),
                const SizedBox(height: 16),
                Text(
                  '当前为本地离线模式',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  '登录账号后可开启多设备实时云同步，并通过唯一短码、邀请码或账号邀请家人共同照料小猫。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.textSecondary),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: <Widget>[
                    FilledButton.icon(
                      key: const ValueKey<String>('account-go-login'),
                      onPressed: () => context.push('/account/auth'),
                      icon: const Icon(Icons.login_rounded),
                      label: const Text('登录账号'),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('account-go-register'),
                      onPressed: () =>
                          context.push('/account/auth?mode=register'),
                      icon: const Icon(Icons.person_add_outlined),
                      label: const Text('注册新账号'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSignedInBody(
    BuildContext context,
    CreamPalette palette,
    AuthUserSummary user,
    CachedProfile? profile,
    SyncUiState syncState,
  ) {
    final AsyncValue<List<IncomingInviteInfo>> invites = ref.watch(
      incomingInvitesProvider,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: <Widget>[
        // 1. 个人信息卡
        Material(
          color: palette.surface,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: <Widget>[
                AccountAvatarBadge(
                  avatarKey: profile?.avatarKey ?? 'cream_paw',
                  size: 56,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        profile?.displayName.isNotEmpty == true
                            ? profile!.displayName
                            : (user.email.isNotEmpty ? user.email : '铲屎官'),
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      if (profile?.username.isNotEmpty == true)
                        Text(
                          '@${profile!.username}',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: palette.textSecondary),
                        ),
                      if (user.email.isNotEmpty)
                        Text(
                          user.email,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: palette.textSecondary),
                        ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('account-edit-profile'),
                  onPressed: () => _editProfile(profile),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('编辑'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // 2. 实时云同步状态卡
        Material(
          color: palette.surface,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      syncState.status == SyncStatus.error
                          ? Icons.cloud_off_outlined
                          : syncState.realtimeConnected
                          ? Icons.cloud_done_outlined
                          : Icons.cloud_sync_outlined,
                      color: syncState.status == SyncStatus.error
                          ? Theme.of(context).colorScheme.error
                          : Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _syncHeadline(syncState),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    FilledButton.tonalIcon(
                      key: const ValueKey<String>('account-sync-now'),
                      onPressed: syncState.status == SyncStatus.syncing
                          ? null
                          : () => ref
                                .read(syncEngineProvider)
                                .syncNow(forceFullPull: true),
                      icon: syncState.status == SyncStatus.syncing
                          ? const SizedBox.square(
                              dimension: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync_rounded, size: 18),
                      label: const Text('立即同步'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (syncState.lastSyncedAt != null)
                  Text(
                    '上次同步：${DateFormat('M月d日 HH:mm:ss').format(syncState.lastSyncedAt!.toLocal())}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                if (syncState.pendingCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '待上传改动：${syncState.pendingCount} 条（有网后自动续传）',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                if (syncState.lastError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      syncState.lastError!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                Text(
                  '已启用轻量实时同步：猫咪资料、猫咪头像、记录与提醒规则在多设备与共同管理员之间自动同步；记录照片、主页背景与首页磁贴布局保留在各自本机。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // 3. 输入邀请码加入小猫
        Material(
          color: palette.surface,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '通过邀请码加入共同管理',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  '输入家人分享的 8 位邀请码，立即同步并共同管理这只小猫。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>('account-redeem-input'),
                        controller: _inviteCodeController,
                        enabled: !_redeeming,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          labelText: '8 位邀请码',
                          hintText: '例如 K7M9P2X4',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onSubmitted: (_) => _redeemInviteCode(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      key: const ValueKey<String>('account-redeem-submit'),
                      onPressed: _redeeming ? null : _redeemInviteCode,
                      child: _redeeming
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('加入'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // 4. 收到的账号定向邀请
        Material(
          color: palette.surface,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '收到的共同管理邀请',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: '刷新邀请',
                      onPressed: () => ref.invalidate(incomingInvitesProvider),
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                invites.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (Object error, StackTrace _) => Text(
                    mapCloudErrorMessage(error),
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                  data: (List<IncomingInviteInfo> list) {
                    if (list.isEmpty) {
                      return Text(
                        '暂无待处理的邀请。他人可通过你的用户名或邮箱向你发送共同管理邀请。',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: palette.textSecondary,
                        ),
                      );
                    }
                    return Column(
                      children: <Widget>[
                        for (final IncomingInviteInfo item in list)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: palette.surfaceVariant,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Row(
                                    children: <Widget>[
                                      AccountAvatarBadge(
                                        avatarKey: item.inviterAvatarKey,
                                        size: 36,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Text(
                                              '${item.inviterDisplayName} 邀请你共同管理「${item.catName}」',
                                              style: Theme.of(
                                                context,
                                              ).textTheme.titleSmall,
                                            ),
                                            Text(
                                              '猫咪 ID：${item.shareCode}',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    color:
                                                        palette.textSecondary,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: <Widget>[
                                      TextButton(
                                        onPressed: _respondingInviteId != null
                                            ? null
                                            : () => _respondInvite(item, false),
                                        child: const Text('拒绝'),
                                      ),
                                      const SizedBox(width: 8),
                                      FilledButton(
                                        onPressed: _respondingInviteId != null
                                            ? null
                                            : () => _respondInvite(item, true),
                                        child: _respondingInviteId == item.id
                                            ? const SizedBox.square(
                                                dimension: 14,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                              )
                                            : const Text('接受并同步'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),

        // 5. 退出登录
        OutlinedButton.icon(
          key: const ValueKey<String>('account-sign-out'),
          style: OutlinedButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: _signingOut ? null : _confirmSignOut,
          icon: const Icon(Icons.logout_rounded),
          label: Text(_signingOut ? '正在退出…' : '退出登录'),
        ),
      ],
    );
  }

  String _syncHeadline(SyncUiState state) {
    return switch (state.status) {
      SyncStatus.guest => '本地模式',
      SyncStatus.syncing => '正在同步云端数据…',
      SyncStatus.error => '同步暂时失败（可继续离线记录）',
      SyncStatus.synced =>
        state.realtimeConnected ? '云同步已开启 · 实时连接中' : '云同步已开启 · 已同步',
      SyncStatus.idle => '云同步准备就绪',
    };
  }
}

class _EditProfileSheet extends ConsumerStatefulWidget {
  const _EditProfileSheet({
    required this.initialDisplayName,
    required this.initialAvatarKey,
  });

  final String initialDisplayName;
  final String initialAvatarKey;

  @override
  ConsumerState<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends ConsumerState<_EditProfileSheet> {
  late final TextEditingController _nameController = TextEditingController(
    text: widget.initialDisplayName,
  );
  late String _avatarKey = widget.initialAvatarKey;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final String name = _nameController.text.trim();
    if (name.isEmpty || name.length > 32) {
      setState(() => _error = '昵称长度须在 1–32 个字符之间');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(cloudGatewayProvider)
          .updateMyProfile(displayName: name, avatarKey: _avatarKey);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = mapCloudErrorMessage(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '编辑个人资料',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _nameController,
              enabled: !_saving,
              maxLength: 32,
              decoration: const InputDecoration(
                labelText: '昵称',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Text('预设头像', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: <Widget>[
                for (final AccountAvatarPreset preset in accountAvatarPresets)
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: _saving
                        ? null
                        : () => setState(() => _avatarKey = preset.key),
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _avatarKey == preset.key
                              ? Theme.of(context).colorScheme.primary
                              : Colors.transparent,
                          width: 2.2,
                        ),
                      ),
                      child: AccountAvatarBadge(
                        avatarKey: preset.key,
                        size: 40,
                      ),
                    ),
                  ),
              ],
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('保存资料'),
            ),
          ],
        ),
      ),
    );
  }
}

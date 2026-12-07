import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme/colors.dart';
import '../../core/widgets/paw_toast.dart';
import '../../data/cloud/account_avatars.dart';
import '../../data/cloud/cloud_error_mapper.dart';
import '../../data/cloud/cloud_models.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/db/database.dart';
import '../../data/providers.dart';

class CatSharingPage extends ConsumerStatefulWidget {
  const CatSharingPage({required this.catId, super.key});

  final String catId;

  @override
  ConsumerState<CatSharingPage> createState() => _CatSharingPageState();
}

class _CatSharingPageState extends ConsumerState<CatSharingPage> {
  final TextEditingController _directInviteController = TextEditingController();
  int _expiresHours = 24;
  int _maxUses = 1;
  bool _busy = false;

  @override
  void dispose() {
    _directInviteController.dispose();
    super.dispose();
  }

  Future<void> _copyText(String text, String toast) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showPawToast(context, toast);
  }

  Future<void> _createInviteCode(String catName) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final CatInviteCodeInfo created = await ref
          .read(cloudGatewayProvider)
          .createInviteCode(
            catId: widget.catId,
            expiresHours: _expiresHours,
            maxUses: _maxUses,
          );
      ref.invalidate(catSharingOverviewProvider(widget.catId));
      if (!mounted) return;
      final String shareText =
          '邀请你共同管理小猫「$catName」，登录猫咪档案 App 后在「账号与云同步」输入邀请码：${created.code}';
      await showDialog<void>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: const Text('邀请码已生成'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SelectableText(
                created.code,
                style: Theme.of(dialogContext).textTheme.headlineMedium
                    ?.copyWith(letterSpacing: 4, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Text(
                '有效期 $_expiresHours 小时 · 最多使用 $_maxUses 次',
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('关闭'),
            ),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: shareText));
                if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                if (mounted) showPawToast(context, '已复制邀请口令，可直接发送给家人');
              },
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: const Text('复制邀请口令'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) showPawToast(context, mapCloudErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendDirectInvite() async {
    final String ident = _directInviteController.text.trim();
    if (ident.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(cloudGatewayProvider)
          .createDirectInvite(catId: widget.catId, identifier: ident);
      _directInviteController.clear();
      ref.invalidate(catSharingOverviewProvider(widget.catId));
      if (mounted) showPawToast(context, '已发送共同管理邀请，对方将在应用内实时收到');
    } catch (error) {
      if (mounted) showPawToast(context, mapCloudErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revokeCode(String inviteId) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(cloudGatewayProvider).revokeInviteCode(inviteId);
      ref.invalidate(catSharingOverviewProvider(widget.catId));
      if (mounted) showPawToast(context, '已撤销该邀请码');
    } catch (error) {
      if (mounted) showPawToast(context, mapCloudErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revokeDirectInvite(String inviteId) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(cloudGatewayProvider).revokeDirectInvite(inviteId);
      ref.invalidate(catSharingOverviewProvider(widget.catId));
      if (mounted) showPawToast(context, '已撤回该定向邀请');
    } catch (error) {
      if (mounted) showPawToast(context, mapCloudErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeMember(CatMemberInfo member) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text('移出 ${member.displayName}？'),
        content: const Text('移出后，对方设备上的这只小猫数据会被移除，不再参与同步。'),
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
            child: const Text('确认移出'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(cloudGatewayProvider)
          .removeCatMember(catId: widget.catId, targetUserId: member.userId);
      ref.invalidate(catSharingOverviewProvider(widget.catId));
      await ref.read(syncEngineProvider).syncNow();
      if (mounted) showPawToast(context, '已移出 ${member.displayName}');
    } catch (error) {
      if (mounted) showPawToast(context, mapCloudErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _transferOwnership(CatMemberInfo member) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text('将创建者身份转让给 ${member.displayName}？'),
        content: const Text('转让后你将变为共同管理员，彻底删除小猫与移除成员权限将移交给对方。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认转让'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(cloudGatewayProvider)
          .transferCatOwnership(catId: widget.catId, newOwnerId: member.userId);
      ref.invalidate(catSharingOverviewProvider(widget.catId));
      await ref.read(syncEngineProvider).syncNow();
      if (mounted) showPawToast(context, '已将创建者身份转让给 ${member.displayName}');
    } catch (error) {
      if (mounted) showPawToast(context, mapCloudErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _leaveCat(String catName) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text('退出共同管理「$catName」？'),
        content: const Text('退出后这只小猫将从你的列表移除，但不会影响创建者及其他共同管理员的数据。'),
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
    setState(() => _busy = true);
    try {
      await ref.read(syncEngineProvider).leaveSharedCat(widget.catId);
      if (mounted) {
        showPawToast(context, '已退出共同管理「$catName」');
        context.go('/');
      }
    } catch (error) {
      if (mounted) showPawToast(context, mapCloudErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AuthUserSummary? user = ref.watch(authUserProvider).value;
    final Cat? cat = ref.watch(catProvider(widget.catId)).value;
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);

    return Scaffold(
      appBar: AppBar(
        title: Text(cat == null ? '共同管理' : '共同管理 · ${cat.name}'),
        leading: IconButton(
          tooltip: '返回',
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/cats/${Uri.encodeComponent(widget.catId)}');
            }
          },
          icon: const Icon(Icons.arrow_back),
        ),
        actions: <Widget>[
          if (user != null)
            IconButton(
              tooltip: '刷新',
              onPressed: () =>
                  ref.invalidate(catSharingOverviewProvider(widget.catId)),
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: user == null
                ? _buildNeedLogin(context, palette)
                : _buildOverview(context, palette, user, cat),
          ),
        ),
      ),
    );
  }

  Widget _buildNeedLogin(BuildContext context, CreamPalette palette) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Material(
          color: palette.surface,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.group_add_outlined, size: 48),
                const SizedBox(height: 12),
                Text(
                  '登录后即可邀请共同管理',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  '登录账号并同步这只小猫后，系统会自动生成唯一猫咪 ID，支持邀请码与按账号邀请家人共同维护。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.textSecondary),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: () => context.push('/account/auth'),
                  child: const Text('前往登录 / 注册'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverview(
    BuildContext context,
    CreamPalette palette,
    AuthUserSummary user,
    Cat? cat,
  ) {
    final AsyncValue<CatSharingOverview> overviewAsync = ref.watch(
      catSharingOverviewProvider(widget.catId),
    );

    return overviewAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object error, StackTrace _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.cloud_sync_outlined, size: 48),
              const SizedBox(height: 12),
              Text(
                mapCloudErrorMessage(error),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: () async {
                  await ref.read(syncEngineProvider).syncNow();
                  ref.invalidate(catSharingOverviewProvider(widget.catId));
                },
                child: const Text('先同步并重试'),
              ),
            ],
          ),
        ),
      ),
      data: (CatSharingOverview data) {
        final bool isOwner = data.myRole == CatRole.owner;
        final String catName = cat?.name ?? '这只小猫';
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: <Widget>[
            // 1. 唯一短码卡片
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
                        Expanded(
                          child: Text(
                            '小猫唯一 ID',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        Chip(
                          label: Text(data.myRole.label),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: SelectableText(
                            data.shareCode,
                            key: const ValueKey<String>('cat-share-code'),
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.5,
                                ),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              _copyText(data.shareCode, '已复制猫咪 ID'),
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: const Text('复制'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '所有共同管理员共享猫咪资料、全部记录与周期提醒；照片与首页磁贴布局保留在各自设备。',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: palette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // 2. 方式 1：生成邀请码
            Material(
              color: palette.surface,
              borderRadius: BorderRadius.circular(24),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      '方式一 · 生成邀请码',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        ChoiceChip(
                          label: const Text('24 小时有效'),
                          selected: _expiresHours == 24,
                          onSelected: (_) =>
                              setState(() => _expiresHours = 24),
                        ),
                        ChoiceChip(
                          label: const Text('7 天有效'),
                          selected: _expiresHours == 168,
                          onSelected: (_) =>
                              setState(() => _expiresHours = 168),
                        ),
                        ChoiceChip(
                          label: const Text('限 1 人'),
                          selected: _maxUses == 1,
                          onSelected: (_) => setState(() => _maxUses = 1),
                        ),
                        ChoiceChip(
                          label: const Text('限 5 人'),
                          selected: _maxUses == 5,
                          onSelected: (_) => setState(() => _maxUses = 5),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      key: const ValueKey<String>('sharing-create-code'),
                      onPressed: _busy ? null : () => _createInviteCode(catName),
                      icon: const Icon(Icons.key_rounded, size: 18),
                      label: const Text('生成新邀请码'),
                    ),
                    if (data.activeInviteCodes.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 16),
                      Text(
                        '当前有效邀请码',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const SizedBox(height: 8),
                      for (final CatInviteCodeInfo code
                          in data.activeInviteCodes)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            code.code,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.5,
                            ),
                          ),
                          subtitle: Text(
                            '已用 ${code.usedCount}/${code.maxUses} · 截止 ${DateFormat('M/d HH:mm').format(code.expiresAt.toLocal())}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              IconButton(
                                tooltip: '复制邀请码',
                                onPressed: () => _copyText(
                                  code.code,
                                  '已复制邀请码 ${code.code}',
                                ),
                                icon: const Icon(Icons.copy_rounded, size: 18),
                              ),
                              if (isOwner || code.createdBy == user.id)
                                IconButton(
                                  tooltip: '撤销邀请码',
                                  onPressed: _busy
                                      ? null
                                      : () => _revokeCode(code.id),
                                  icon: Icon(
                                    Icons.cancel_outlined,
                                    size: 18,
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // 3. 方式 2：按对方账号定向邀请
            Material(
              color: palette.surface,
              borderRadius: BorderRadius.circular(24),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      '方式二 · 按账号定向邀请',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '输入对方的注册邮箱或用户名，邀请会实时推送至对方的「账号与云同步」页面。',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: palette.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: TextField(
                            key: const ValueKey<String>(
                              'sharing-direct-invite-input',
                            ),
                            controller: _directInviteController,
                            enabled: !_busy,
                            decoration: const InputDecoration(
                              labelText: '对方邮箱或用户名',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            onSubmitted: (_) => _sendDirectInvite(),
                          ),
                        ),
                        const SizedBox(width: 10),
                        FilledButton(
                          key: const ValueKey<String>(
                            'sharing-direct-invite-submit',
                          ),
                          onPressed: _busy ? null : _sendDirectInvite,
                          child: const Text('发送'),
                        ),
                      ],
                    ),
                    if (data.pendingDirectInvites.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 16),
                      Text(
                        '等待对方接受',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const SizedBox(height: 8),
                      for (final CatDirectInviteInfo invite
                          in data.pendingDirectInvites)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: AccountAvatarBadge(
                            avatarKey: invite.inviteeAvatarKey,
                            size: 36,
                          ),
                          title: Text(invite.inviteeDisplayName),
                          subtitle: Text('@${invite.inviteeUsername} · 待接受'),
                          trailing: (isOwner || invite.inviterId == user.id)
                              ? TextButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _revokeDirectInvite(invite.id),
                                  child: const Text('撤回'),
                                )
                              : null,
                        ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // 4. 共同管理员列表
            Material(
              color: palette.surface,
              borderRadius: BorderRadius.circular(24),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      '共同管理员（${data.members.length} 人）',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    for (final CatMemberInfo member in data.members)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: AccountAvatarBadge(
                          avatarKey: member.avatarKey,
                          size: 40,
                        ),
                        title: Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                member.displayName,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (member.userId == user.id)
                              Padding(
                                padding: const EdgeInsets.only(left: 6),
                                child: Text(
                                  '（我）',
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(color: palette.textSecondary),
                                ),
                              ),
                          ],
                        ),
                        subtitle: Text(
                          '@${member.username} · ${member.role.label}',
                        ),
                        trailing: isOwner && member.role != CatRole.owner
                            ? PopupMenuButton<String>(
                                tooltip: '管理成员',
                                onSelected: (String action) {
                                  if (action == 'transfer') {
                                    _transferOwnership(member);
                                  } else if (action == 'remove') {
                                    _removeMember(member);
                                  }
                                },
                                itemBuilder: (_) => const <PopupMenuEntry<String>>[
                                  PopupMenuItem<String>(
                                    value: 'transfer',
                                    child: Text('转让创建者身份'),
                                  ),
                                  PopupMenuItem<String>(
                                    value: 'remove',
                                    child: Text('移出共同管理'),
                                  ),
                                ],
                              )
                            : null,
                      ),
                  ],
                ),
              ),
            ),
            if (!isOwner) ...<Widget>[
              const SizedBox(height: 20),
              OutlinedButton.icon(
                key: const ValueKey<String>('sharing-leave-cat'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: _busy ? null : () => _leaveCat(catName),
                icon: const Icon(Icons.exit_to_app_rounded),
                label: const Text('退出共同管理'),
              ),
            ],
          ],
        );
      },
    );
  }
}

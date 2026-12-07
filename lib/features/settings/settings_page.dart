import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/colors.dart';
import '../../core/widgets/paw_toast.dart';
import '../../data/cloud/account_avatars.dart';
import '../../data/cloud/cloud_models.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/db/database.dart';
import '../../data/models/history_range.dart';
import '../../data/models/record_type.dart';
import '../../data/photo/photo_store.dart';
import '../../data/providers.dart';
import '../cat/widgets/stored_photo.dart';
import 'app_settings.dart';
import 'backup_section.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({this.backupSectionBuilder, super.key});

  final WidgetBuilder? backupSectionBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final write = ref.watch(appSettingsWriteStateProvider);
    final backupBusy = ref.watch(
      backupUiStateProvider.select((state) => state.busy),
    );
    final value = settings.value ?? const AppSettings();
    final controller = ref.read(appSettingsProvider.notifier);
    final enabled =
        settings.hasValue &&
        !settings.isLoading &&
        !settings.hasError &&
        !write.busy;
    final palette = CreamPalette.of(Theme.of(context).brightness);
    return PopScope(
      canPop: !backupBusy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('设置'),
          leading: IconButton(
            tooltip: '返回',
            onPressed: backupBusy
                ? null
                : () {
                    if (context.canPop()) {
                      context.pop();
                    } else {
                      context.go('/');
                    }
                  },
            icon: const Icon(Icons.arrow_back),
          ),
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  if (settings.isLoading)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Semantics(
                        liveRegion: true,
                        child: const Text('正在读取设置…'),
                      ),
                    ),
                  if (settings.hasError)
                    _SettingsNotice(
                      message: '设置暂时读取失败，请重试',
                      action: '重新读取',
                      onAction: () => ref.invalidate(appSettingsProvider),
                    ),
                  if (write.busy)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Semantics(
                        liveRegion: true,
                        child: const Text('正在保存设置…'),
                      ),
                    ),
                  if (write.error != null)
                    _SettingsNotice(
                      message: write.error!,
                      action: '重试保存',
                      onAction: write.busy ? null : controller.retryLastWrite,
                    ),
                  _AccountSyncCard(palette: palette),
                  const SizedBox(height: 20),
                  _SettingsSection(
                    title: '外观与动效',
                    children: [
                      InputDecorator(
                        decoration: InputDecoration(
                          labelText: '外观',
                          border: const OutlineInputBorder(),
                          enabled: enabled,
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<ThemeMode>(
                            key: const ValueKey('settings-theme'),
                            value: value.themeMode,
                            isDense: true,
                            isExpanded: true,
                            items: const [
                              DropdownMenuItem(
                                value: ThemeMode.system,
                                child: Text('跟随系统'),
                              ),
                              DropdownMenuItem(
                                value: ThemeMode.light,
                                child: Text('浅色'),
                              ),
                              DropdownMenuItem(
                                value: ThemeMode.dark,
                                child: Text('深色'),
                              ),
                            ],
                            onChanged: enabled
                                ? (mode) {
                                    if (mode != null) {
                                      controller.setThemeMode(mode);
                                    }
                                  }
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SwitchListTile.adaptive(
                        key: const ValueKey('settings-reduce-motion'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('减弱动画'),
                        subtitle: const Text('减少切换与反馈动效，同时遵循系统的减弱动画设置。'),
                        value: value.reduceMotion,
                        onChanged: enabled ? controller.setReduceMotion : null,
                      ),
                      const Divider(height: 20),
                      _HomeBackgroundSetting(
                        settings: value,
                        enabled: enabled,
                        palette: palette,
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  _SettingsSection(
                    title: '提醒',
                    children: [
                      SwitchListTile.adaptive(
                        key: const ValueKey('settings-system-notifications'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('系统通知'),
                        subtitle: const Text('控制系统推送，应用内的提醒待办会继续显示。'),
                        value: value.systemNotificationsEnabled,
                        onChanged: enabled
                            ? controller.setSystemNotificationsEnabled
                            : null,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 16,
                        runSpacing: 8,
                        children: [
                          const Text('通知时间'),
                          OutlinedButton.icon(
                            key: const ValueKey('settings-notification-time'),
                            onPressed:
                                enabled && value.systemNotificationsEnabled
                                ? () => _pickTime(context, ref, value)
                                : null,
                            icon: const Icon(Icons.schedule, size: 18),
                            label: Text(_formatTime(value)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '按设备本地时间提醒；开启系统通知后仍需授予系统权限。',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: palette.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ListTile(
                        key: const ValueKey('settings-manage-reminders'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('管理提醒规则'),
                        subtitle: const Text('按猫咪设置外驱、内驱、疫苗等周期与通知权限'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push('/reminders'),
                      ),
                      const Divider(height: 8),
                      ListTile(
                        key: const ValueKey('settings-default-intervals'),
                        contentPadding: EdgeInsets.zero,
                        enabled: enabled,
                        title: const Text('默认护理周期模板'),
                        subtitle: Text(
                          _intervalTemplateSummary(value),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const Icon(Icons.tune_outlined),
                        onTap: enabled
                            ? () => _openDefaultIntervalsSheet(context)
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  _SettingsSection(
                    title: '交互与偏好',
                    children: [
                      SwitchListTile.adaptive(
                        key: const ValueKey('settings-haptics'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('触觉反馈'),
                        subtitle: const Text('滚动滚筒与拖拽磁贴时的轻触震动反馈。'),
                        value: value.hapticsEnabled,
                        onChanged: enabled
                            ? controller.setHapticsEnabled
                            : null,
                      ),
                      const SizedBox(height: 12),
                      InputDecorator(
                        decoration: InputDecoration(
                          labelText: '默认趋势时间范围',
                          border: const OutlineInputBorder(),
                          enabled: enabled,
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<HistoryRange>(
                            key: const ValueKey('settings-default-history-range'),
                            value: value.defaultHistoryRange,
                            isDense: true,
                            isExpanded: true,
                            items: const [
                              DropdownMenuItem(
                                value: HistoryRange.days30,
                                child: Text('最近 30 天'),
                              ),
                              DropdownMenuItem(
                                value: HistoryRange.days90,
                                child: Text('最近 90 天'),
                              ),
                              DropdownMenuItem(
                                value: HistoryRange.all,
                                child: Text('全部历史'),
                              ),
                            ],
                            onChanged: enabled
                                ? (range) {
                                    if (range != null) {
                                      controller.setDefaultHistoryRange(range);
                                    }
                                  }
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (backupSectionBuilder != null)
                    backupSectionBuilder!(context)
                  else
                    const _SettingsSection(
                      title: '数据备份',
                      children: [Text('猫咪档案、记录和照片保存在本机。请妥善保存导出的备份文件。')],
                    ),
                  const SizedBox(height: 20),
                  _SettingsSection(
                    title: '关于猫咪档案',
                    children: [
                      const Text('把相伴的日子，一次次记下来。'),
                      const SizedBox(height: 12),
                      Text(
                        '未登录时数据仅保存在当前设备，不会自动同步到其他设备；登录后自动同步猫咪资料、猫咪头像、记录与提醒规则，记录照片、主页背景与首页磁贴布局仍保留在本机。',
                        style: TextStyle(color: palette.textSecondary),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Web 版使用当前浏览器的站点存储；清理站点数据会移除本地档案和照片。',
                        style: TextStyle(color: palette.textSecondary),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _intervalTemplateSummary(AppSettings settings) {
    if (settings.defaultIntervals.isEmpty) {
      return '自定义外驱、内驱、剪指甲等默认间隔，新建猫咪自动沿用';
    }
    final List<String> parts = <String>[];
    for (final RecordType type in RecordType.values.where(
      (RecordType t) => t.hasSchedule,
    )) {
      final int? custom = settings.defaultIntervals[type.storageKey];
      if (custom != null) {
        parts.add('${type.label} $custom 天');
      }
    }
    if (parts.isEmpty) return '自定义外驱、内驱、剪指甲等默认间隔，新建猫咪自动沿用';
    return '已自定义：${parts.take(3).join(' · ')}${parts.length > 3 ? ' 等 ${parts.length} 项' : ''}';
  }

  Future<void> _openDefaultIntervalsSheet(BuildContext context) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (_) => const _DefaultIntervalsSheet(),
      );

  Future<void> _pickTime(
    BuildContext context,
    WidgetRef ref,
    AppSettings settings,
  ) async {
    final selected = await showTimePicker(
      context: context,
      initialTime: settings.notificationTime,
      initialEntryMode: TimePickerEntryMode.input,
      helpText: '提醒时间',
      confirmText: '确定',
      cancelText: '取消',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (selected != null && context.mounted) {
      await ref
          .read(appSettingsProvider.notifier)
          .setNotificationTime(selected);
    }
  }
}

String _formatTime(AppSettings settings) =>
    '${settings.notificationHour.toString().padLeft(2, '0')}:'
    '${settings.notificationMinute.toString().padLeft(2, '0')}';

class _DefaultIntervalsSheet extends ConsumerStatefulWidget {
  const _DefaultIntervalsSheet();

  @override
  ConsumerState<_DefaultIntervalsSheet> createState() =>
      _DefaultIntervalsSheetState();
}

class _DefaultIntervalsSheetState
    extends ConsumerState<_DefaultIntervalsSheet> {
  bool _applyingAll = false;

  static final List<RecordType> _templateTypes = RecordType.values
      .where((RecordType type) => type.hasSchedule)
      .toList(growable: false);

  Future<void> _editType(
    BuildContext context,
    RecordType type,
    int currentDays,
  ) async {
    final int? updated = await showDialog<int>(
      context: context,
      builder: (_) => _IntervalNumberDialog(
        type: type,
        initialDays: currentDays,
      ),
    );
    if (updated != null && mounted) {
      await ref
          .read(appSettingsProvider.notifier)
          .setDefaultInterval(type, updated);
    }
  }

  Future<void> _applyToExistingCats(AppSettings settings) async {
    if (_applyingAll) return;
    setState(() => _applyingAll = true);
    try {
      final repo = ref.read(reminderRepositoryProvider);
      final Map<RecordType, int> intervals = <RecordType, int>{
        for (final RecordType type in _templateTypes)
          type: settings.defaultIntervalFor(type),
      };
      final int updatedCats = await repo.applyDefaultIntervalsToAllCats(
        intervals,
      );
      if (mounted) {
        showPawToast(
          context,
          updatedCats == 0
              ? '还没有猫咪档案，新建猫咪时将自动使用此模板'
              : '已将周期天数同步到 $updatedCats 只猫咪（保留原有开关状态）',
        );
      }
    } catch (_) {
      if (mounted) showPawToast(context, '同步失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _applyingAll = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppSettings settings =
        ref.watch(appSettingsProvider).value ?? const AppSettings();
    final bool writeBusy = ref.watch(appSettingsWriteStateProvider).busy;
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);
    final bool busy = writeBusy || _applyingAll;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 16, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '默认护理周期模板',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '新建猫咪会自动套用以下默认间隔，也可以一键同步到现有猫咪。',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (settings.defaultIntervals.isNotEmpty)
                  TextButton(
                    key: const ValueKey('default-intervals-reset'),
                    onPressed: busy
                        ? null
                        : () => ref
                              .read(appSettingsProvider.notifier)
                              .resetDefaultIntervals(),
                    child: const Text('恢复默认'),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              itemCount: _templateTypes.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (BuildContext context, int index) {
                final RecordType type = _templateTypes[index];
                final int days = settings.defaultIntervalFor(type);
                final bool customized =
                    settings.defaultIntervals.containsKey(type.storageKey);
                return ListTile(
                  key: ValueKey('default-interval-${type.storageKey}'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: Icon(
                    type.icon,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  title: Text(type.label),
                  subtitle: Text(
                    customized
                        ? '已自定义（系统推荐 ${type.recommendedIntervalDays} 天）'
                        : '系统推荐默认',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '每 $days 天',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: customized
                              ? Theme.of(context).colorScheme.primary
                              : palette.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right, size: 18),
                    ],
                  ),
                  onTap: busy ? null : () => _editType(context, type, days),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('default-intervals-apply-all'),
                    onPressed: busy ? null : () => _applyToExistingCats(settings),
                    icon: _applyingAll
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_outlined, size: 18),
                    label: Text(_applyingAll ? '同步中…' : '同步到现有猫咪'),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('完成'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _IntervalNumberDialog extends StatefulWidget {
  const _IntervalNumberDialog({
    required this.type,
    required this.initialDays,
  });

  final RecordType type;
  final int initialDays;

  @override
  State<_IntervalNumberDialog> createState() => _IntervalNumberDialogState();
}

class _IntervalNumberDialogState extends State<_IntervalNumberDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _controller = TextEditingController(
    text: '${widget.initialDays}',
  )..addListener(() => setState(() {}));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final int? parsed = int.tryParse(_controller.text.trim());
    return AlertDialog(
      title: Text('${widget.type.label}默认间隔'),
      scrollable: true,
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextFormField(
              key: const ValueKey('default-interval-input'),
              controller: _controller,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: InputDecoration(
                labelText: '默认间隔（天）',
                helperText: '1–3650 天，系统推荐 ${widget.type.recommendedIntervalDays} 天',
                border: const OutlineInputBorder(),
              ),
              validator: (String? value) {
                final int? days = int.tryParse(value?.trim() ?? '');
                return days == null || days < 1 || days > 3650
                    ? '请输入 1–3650 的整数天数'
                    : null;
              },
            ),
            if (widget.type.intervalPresets.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: <Widget>[
                  for (final int days in widget.type.intervalPresets)
                    ChoiceChip(
                      label: Text('$days 天'),
                      selected: parsed == days,
                      onSelected: (_) => _controller.text = '$days',
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              Navigator.of(context).pop(int.parse(_controller.text.trim()));
            }
          },
          child: const Text('确定'),
        ),
      ],
    );
  }
}

class _AccountSyncCard extends ConsumerWidget {
  const _AccountSyncCard({required this.palette});

  final CreamPalette palette;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AuthUserSummary? user = ref.watch(authUserProvider).value;
    final CachedProfile? profile = ref.watch(currentUserProfileProvider);
    final SyncUiState syncState =
        ref.watch(syncUiStateProvider).value ?? const SyncUiState();

    return _SettingsSection(
      title: '账号与云同步',
      children: <Widget>[
        if (user == null) ...<Widget>[
          ListTile(
            key: const ValueKey<String>('settings-account-guest'),
            contentPadding: EdgeInsets.zero,
            leading: const AccountAvatarBadge(avatarKey: 'cream_paw', size: 44),
            title: const Text('登录 / 注册账号'),
            subtitle: const Text('开启实时云同步，并邀请家人共同管理同一只小猫'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/account/auth'),
          ),
        ] else ...<Widget>[
          ListTile(
            key: const ValueKey<String>('settings-account-signed-in'),
            contentPadding: EdgeInsets.zero,
            leading: AccountAvatarBadge(
              avatarKey: profile?.avatarKey ?? 'cream_paw',
              size: 44,
            ),
            title: Row(
              children: <Widget>[
                Flexible(
                  child: Text(
                    profile?.displayName.isNotEmpty == true
                        ? profile!.displayName
                        : (user.email.isNotEmpty ? user.email : '已登录账号'),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (syncState.incomingInvitesCount > 0) ...<Widget>[
                  const SizedBox(width: 8),
                  Badge.count(count: syncState.incomingInvitesCount),
                ],
              ],
            ),
            subtitle: Text(_subtitle(profile, syncState)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/account'),
          ),
        ],
      ],
    );
  }

  String _subtitle(CachedProfile? profile, SyncUiState state) {
    final String status = switch (state.status) {
      SyncStatus.syncing => '正在同步…',
      SyncStatus.error => '同步重试中',
      SyncStatus.synced => state.realtimeConnected ? '实时云同步已连接' : '云端已同步',
      _ => '已开启云同步',
    };
    final String handle =
        profile?.username.isNotEmpty == true ? '@${profile!.username} · ' : '';
    final String pending = state.pendingCount > 0
        ? ' · 待上传 ${state.pendingCount} 条'
        : '';
    return '$handle$status$pending';
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final palette = CreamPalette.of(Theme.of(context).brightness);
    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _SettingsNotice extends StatelessWidget {
  const _SettingsNotice({
    required this.message,
    required this.action,
    required this.onAction,
  });
  final String message;
  final String action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(liveRegion: true, child: Text(message)),
        TextButton(onPressed: onAction, child: Text(action)),
      ],
    ),
  );
}

class _HomeBackgroundSetting extends ConsumerStatefulWidget {
  const _HomeBackgroundSetting({
    required this.settings,
    required this.enabled,
    required this.palette,
  });

  final AppSettings settings;
  final bool enabled;
  final CreamPalette palette;

  @override
  ConsumerState<_HomeBackgroundSetting> createState() =>
      _HomeBackgroundSettingState();
}

class _HomeBackgroundSettingState
    extends ConsumerState<_HomeBackgroundSetting> {
  bool _picking = false;
  double? _draggingDim;

  Future<void> _pickImage() async {
    if (_picking || !widget.enabled) return;
    setState(() => _picking = true);
    String? committedPath;
    try {
      final PhotoStore store = ref.read(photoStoreProvider);
      final List<PendingPhoto> picked = await store.pickGallery(maxCount: 1);
      if (!mounted || picked.isEmpty) return;
      final List<String> savedPaths = await store.commit(<PendingPhoto>[
        picked.first,
      ]);
      if (savedPaths.length != 1 || savedPaths.single.trim().isEmpty) {
        throw const PhotoDecodeException();
      }
      committedPath = savedPaths.single;
      final String? previousPath = widget.settings.homeBackgroundPath;
      await ref
          .read(appSettingsProvider.notifier)
          .setHomeBackgroundPath(committedPath);
      if (!mounted) return;
      if (ref.read(appSettingsWriteStateProvider).error != null) {
        try {
          await store.delete(committedPath);
        } catch (_) {}
        return;
      }
      if (previousPath != null &&
          previousPath.isNotEmpty &&
          previousPath != committedPath) {
        try {
          await store.delete(previousPath);
        } catch (_) {
          // 启动孤儿清理会兜底回收旧背景文件。
        }
      }
      if (mounted) {
        showPawToast(context, '已更新主页背景');
      }
    } on PhotoDecodeException catch (error) {
      if (mounted) showPawToast(context, error.toString());
    } on PlatformException catch (error) {
      if (mounted) {
        final String code = error.code.toLowerCase();
        if (code == 'already_active') return;
        final bool denied =
            code.contains('denied') || code.contains('permission');
        showPawToast(context, denied ? '未获得相册权限，可在系统设置中开启' : '无法读取所选图片，请重试');
      }
    } catch (_) {
      if (committedPath != null) {
        try {
          await ref.read(photoStoreProvider).delete(committedPath);
        } catch (_) {}
      }
      if (mounted) {
        showPawToast(context, '更换背景失败，请重试');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _clearImage() async {
    if (_picking || !widget.enabled) return;
    final String? previousPath = widget.settings.homeBackgroundPath;
    if (previousPath == null || previousPath.isEmpty) return;
    setState(() => _picking = true);
    try {
      await ref.read(appSettingsProvider.notifier).clearHomeBackground();
      if (!mounted) return;
      if (ref.read(appSettingsWriteStateProvider).error == null) {
        try {
          await ref.read(photoStoreProvider).delete(previousPath);
        } catch (_) {}
        if (mounted) {
          showPawToast(context, '已恢复默认主页背景');
        }
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final String? bgPath = widget.settings.homeBackgroundPath;
    final bool hasCustom = bgPath != null && bgPath.isNotEmpty;
    final double dim = _draggingDim ?? widget.settings.homeBackgroundDim;
    final bool busy = !widget.enabled || _picking;
    final Color primary = Theme.of(context).colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox.square(
                key: const ValueKey<String>('settings-home-bg-preview'),
                dimension: 48,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    if (hasCustom)
                      StoredPhoto(path: bgPath, fit: BoxFit.cover)
                    else
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: <Color>[
                              Color.lerp(
                                widget.palette.background,
                                primary,
                                0.22,
                              )!,
                              Color.lerp(
                                widget.palette.surfaceVariant,
                                primary,
                                0.10,
                              )!,
                            ],
                          ),
                        ),
                        child: Icon(
                          Icons.wallpaper_outlined,
                          size: 20,
                          color: widget.palette.textSecondary,
                        ),
                      ),
                    if (hasCustom)
                      ColoredBox(
                        color: widget.palette.background.withValues(alpha: dim),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('主页背景', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    hasCustom
                        ? '已自定义 · 仅保存在本机，不会同步到其他设备'
                        : '仅保存在本机，不会同步到其他设备',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: widget.palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              key: const ValueKey<String>('settings-pick-home-bg'),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
              ),
              onPressed: busy ? null : _pickImage,
              child: _picking
                  ? const SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(hasCustom ? '更换' : '选择'),
            ),
            if (hasCustom) ...<Widget>[
              const SizedBox(width: 4),
              TextButton(
                key: const ValueKey<String>('settings-clear-home-bg'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                ),
                onPressed: busy ? null : _clearImage,
                child: const Text('恢复默认'),
              ),
            ],
          ],
        ),
        if (hasCustom) ...<Widget>[
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Text(
                '柔光遮罩',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: widget.palette.textSecondary,
                ),
              ),
              Expanded(
                child: Slider(
                  key: const ValueKey<String>('settings-home-bg-dim'),
                  value: dim.clamp(
                    AppSettings.minHomeBackgroundDim,
                    AppSettings.maxHomeBackgroundDim,
                  ),
                  min: AppSettings.minHomeBackgroundDim,
                  max: AppSettings.maxHomeBackgroundDim,
                  divisions: 16,
                  label: '${(dim * 100).round()}%',
                  onChanged: busy
                      ? null
                      : (double v) => setState(() => _draggingDim = v),
                  onChangeEnd: busy
                      ? null
                      : (double v) {
                          setState(() => _draggingDim = null);
                          ref
                              .read(appSettingsProvider.notifier)
                              .setHomeBackgroundDim(v);
                        },
                ),
              ),
              SizedBox(
                width: 38,
                child: Text(
                  '${(dim * 100).round()}%',
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: widget.palette.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme/colors.dart';
import '../../data/db/database.dart';
import '../../data/db/web_database_options.dart';
import '../../data/models/record_type.dart';
import '../../data/models/reminder_schedule.dart';
import '../../data/providers.dart';
import '../cat/widgets/page_status.dart';
import '../record/record_sheet.dart';
import '../settings/app_settings.dart';
import 'reminder_providers.dart';
import 'reminder_rule_editor.dart';

enum _ReminderFilter { all, enabled, actionable }

class RemindersPage extends ConsumerStatefulWidget {
  const RemindersPage({this.initialCatId, super.key});

  final String? initialCatId;

  @override
  ConsumerState<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends ConsumerState<RemindersPage> {
  String? _catId;
  _ReminderFilter _filter = _ReminderFilter.all;

  @override
  void initState() {
    super.initState();
    _catId = widget.initialCatId;
  }

  @override
  void didUpdateWidget(covariant RemindersPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialCatId != widget.initialCatId &&
        widget.initialCatId != null) {
      _catId = widget.initialCatId;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cats = ref.watch(catsProvider);
    final palette = CreamPalette.of(Theme.of(context).brightness);
    return Scaffold(
      appBar: AppBar(
        title: const Text('提醒'),
        leading: IconButton(
          tooltip: '返回',
          onPressed: () {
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
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _NotificationPanel(),
                  const SizedBox(height: 20),
                  ...cats.when<List<Widget>>(
                    loading: () => const [SectionLoading()],
                    error: (error, _) => [
                      SectionError(
                        message: error is WebPersistenceUnavailable
                            ? error.message
                            : '暂时读取失败，请重试',
                        onRetry: () {
                          if (error is WebPersistenceUnavailable) {
                            ref.invalidate(databaseProvider);
                          }
                          ref.invalidate(catsProvider);
                        },
                      ),
                    ],
                    data: (cats) {
                      if (cats.isEmpty) {
                        return [
                          Column(
                            children: [
                              Icon(
                                Icons.pets_outlined,
                                color: palette.textSecondary,
                              ),
                              const SizedBox(height: 12),
                              const Text('先添加一只猫咪，再安排相伴的小事'),
                              const SizedBox(height: 16),
                              FilledButton.icon(
                                onPressed: () => context.push('/cats/new'),
                                icon: const Icon(Icons.add),
                                label: const Text('创建第一只猫'),
                              ),
                            ],
                          ),
                        ];
                      }
                      final selected = ref.watch(selectedCatProvider);
                      final cat = cats.firstWhere(
                        (cat) => cat.id == (_catId ?? selected?.id),
                        orElse: () => cats.first,
                      );
                      return _catReminderItems(cat, cats);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _catReminderItems(Cat cat, List<Cat> cats) {
    final rules = ref.watch(reminderRulesProvider(cat.id));
    final schedule = ref.watch(reminderScheduleProvider);
    final now = ref.watch(reminderClockProvider);
    final palette = CreamPalette.of(Theme.of(context).brightness);
    return <Widget>[
      DropdownButtonFormField<String>(
        key: ValueKey(cat.id),
        initialValue: cat.id,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: '猫咪',
          border: OutlineInputBorder(),
        ),
        items: [
          for (final item in cats)
            DropdownMenuItem(
              value: item.id,
              child: Text(
                item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (id) => setState(() => _catId = id),
      ),
      const SizedBox(height: 12),
      Text(
        '按自己的节奏安排护理和健康记录。关闭提醒会保留周期配置。',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          ChoiceChip(
            key: const ValueKey('reminder-filter-all'),
            label: const Text('全部'),
            selected: _filter == _ReminderFilter.all,
            onSelected: (_) => setState(() => _filter = _ReminderFilter.all),
          ),
          ChoiceChip(
            key: const ValueKey('reminder-filter-enabled'),
            label: const Text('已开启'),
            selected: _filter == _ReminderFilter.enabled,
            onSelected: (_) =>
                setState(() => _filter = _ReminderFilter.enabled),
          ),
          ChoiceChip(
            key: const ValueKey('reminder-filter-actionable'),
            label: const Text('近期 / 逾期'),
            selected: _filter == _ReminderFilter.actionable,
            onSelected: (_) =>
                setState(() => _filter = _ReminderFilter.actionable),
          ),
        ],
      ),
      if (schedule.hasError)
        SectionError(
          message: schedule.error is WebPersistenceUnavailable
              ? (schedule.error! as WebPersistenceUnavailable).message
              : '暂时读取失败，请重试',
          onRetry: () {
            if (schedule.error is WebPersistenceUnavailable) {
              ref.invalidate(databaseProvider);
            }
            ref.invalidate(reminderScheduleProvider);
          },
        ),
      const SizedBox(height: 12),
      ...rules.when<List<Widget>>(
        loading: () => const [SectionLoading()],
        error: (error, _) => [
          SectionError(
            message: error is WebPersistenceUnavailable
                ? error.message
                : '暂时读取失败，请重试',
            onRetry: () {
              if (error is WebPersistenceUnavailable) {
                ref.invalidate(databaseProvider);
              }
              ref.invalidate(reminderRulesProvider(cat.id));
            },
          ),
        ],
        data: (rules) {
          final Map<String, ReminderRule> ruleByType = <String, ReminderRule>{
            for (final ReminderRule rule in rules) rule.recordType: rule,
          };
          final List<Widget> sections = <Widget>[];
          for (final RecordCategory category in RecordCategory.values) {
            final List<RecordType> types =
                (RecordType.grouped[category] ?? const <RecordType>[])
                    .where(
                      (RecordType type) =>
                          type.display == TileDisplayKind.schedule,
                    )
                    .where((RecordType type) {
                      final ReminderRule? rule = ruleByType[type.storageKey];
                      final bool enabled = rule?.enabled ?? false;
                      final ReminderScheduleEntry? entry = schedule.value
                          ?.where(
                            (ReminderScheduleEntry e) =>
                                e.catId == cat.id && e.type == type,
                          )
                          .firstOrNull;
                      return switch (_filter) {
                        _ReminderFilter.all => true,
                        _ReminderFilter.enabled => enabled,
                        _ReminderFilter.actionable =>
                          enabled && (entry?.isActionable(now) == true),
                      };
                    })
                    .toList();
            if (types.isEmpty) continue;
            sections.add(
              Padding(
                padding: EdgeInsets.only(
                  top: sections.isEmpty ? 0 : 10,
                  bottom: 8,
                  left: 4,
                ),
                child: Text(
                  category.label,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: palette.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            );
            for (final RecordType type in types) {
              sections.add(
                _ruleCard(
                  cat: cat,
                  totalCats: cats.length,
                  type: type,
                  rule: ruleByType[type.storageKey],
                  schedule: schedule,
                  now: now,
                ),
              );
            }
          }
          if (sections.isEmpty) {
            return [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Column(
                    children: [
                      Text(
                        _filter == _ReminderFilter.actionable
                            ? '目前没有即将到期或逾期的提醒'
                            : '当前筛选下没有提醒规则',
                        style: TextStyle(color: palette.textSecondary),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () =>
                            setState(() => _filter = _ReminderFilter.all),
                        child: const Text('查看全部规则'),
                      ),
                    ],
                  ),
                ),
              ),
            ];
          }
          return sections;
        },
      ),
    ];
  }

  Widget _ruleCard({
    required Cat cat,
    required int totalCats,
    required RecordType type,
    required ReminderRule? rule,
    required AsyncValue<List<ReminderScheduleEntry>> schedule,
    required DateTime now,
  }) {
    final palette = CreamPalette.of(Theme.of(context).brightness);
    final enabled = rule?.enabled ?? false;
    final interval = rule?.intervalDays ?? type.defaultIntervalDays ?? 30;
    final advance = rule?.advanceDays ?? math.min(3, interval);
    final entry = schedule.value
        ?.where((entry) => entry.catId == cat.id && entry.type == type)
        .firstOrNull;
    final String status;
    if (!enabled) {
      status = '提醒已关闭';
    } else if (schedule.hasError) {
      status = '暂时无法读取到期状态';
    } else if (schedule.isLoading && !schedule.hasValue) {
      status = '正在读取到期状态…';
    } else if (entry?.latestOccurredAt == null || entry?.dueAt == null) {
      status = '先记录一次${type.label}，再计算到期日';
    } else {
      final days = entry!.daysRemaining(now)!;
      final due = DateFormat('yyyy/M/d').format(entry.dueAt!);
      final timing = days < 0
          ? '已逾期 ${-days} 天'
          : days == 0
          ? '今天到期'
          : '还有 $days 天到期';
      status =
          '最近记录 ${DateFormat('yyyy/M/d').format(entry.latestOccurredAt!.toLocal())}\n$timing · $due';
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: palette.surface,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('reminder-${cat.id}-${type.storageKey}'),
          onTap: () => _edit(
            cat,
            type,
            rule,
            latestOccurredAt: entry?.latestOccurredAt,
            totalCats: totalCats,
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      type.icon,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        type.label,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    Semantics(
                      label: '${type.label}提醒',
                      child: Switch.adaptive(
                        key: ValueKey('reminder-switch-${type.storageKey}'),
                        value: enabled,
                        onChanged: (value) => _edit(
                          cat,
                          type,
                          rule,
                          enabled: value,
                          latestOccurredAt: entry?.latestOccurredAt,
                          totalCats: totalCats,
                        ),
                      ),
                    ),
                  ],
                ),
                Text('每 $interval 天 · 提前 $advance 天'),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Text(
                        status,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: entry?.isActionable(now) == true && enabled
                              ? palette.overdue
                              : palette.textSecondary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '记录一次${type.label}',
                      constraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => showRecordSheet(
                        context,
                        catId: cat.id,
                        type: type,
                      ),
                      icon: Icon(
                        Icons.add_circle_outline,
                        size: 20,
                        color: palette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _edit(
    Cat cat,
    RecordType type,
    ReminderRule? rule, {
    bool? enabled,
    DateTime? latestOccurredAt,
    int totalCats = 1,
  }) => showReminderRuleEditor(
    context,
    catId: cat.id,
    type: type,
    rule: rule,
    initialEnabled: enabled,
    latestOccurredAt: latestOccurredAt,
    totalCatCount: totalCats,
  );
}

class _NotificationPanel extends ConsumerWidget {
  const _NotificationPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(notificationControllerProvider);
    final settings = ref.watch(appSettingsProvider);
    final controller = ref.read(notificationControllerProvider.notifier);
    final palette = CreamPalette.of(Theme.of(context).brightness);
    final AppSettings? loadedSettings = settings.value;
    final String? timeLabel = loadedSettings == null
        ? null
        : '${loadedSettings.notificationHour.toString().padLeft(2, '0')}:'
              '${loadedSettings.notificationMinute.toString().padLeft(2, '0')}';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: palette.surfaceVariant,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.notifications_outlined),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '系统通知',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (timeLabel != null &&
                  loadedSettings?.systemNotificationsEnabled == true)
                Text(
                  '每天 $timeLabel',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (!state.supported)
            const Text('当前平台使用应用内提醒')
          else if (settings.isLoading)
            Semantics(liveRegion: true, child: const Text('正在读取通知设置…'))
          else if (settings.hasError || !settings.hasValue) ...[
            const Text('通知设置暂时读取失败，请重试'),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => ref.invalidate(appSettingsProvider),
              icon: const Icon(Icons.refresh),
              label: const Text('重新读取通知设置'),
            ),
          ] else if (!settings.requireValue.systemNotificationsEnabled) ...[
            const Text('系统通知开关已关闭'),
            const SizedBox(height: 8),
            const Text('应用内提醒仍会显示。可在设置中重新开启系统通知。'),
            if (state.busy) ...[
              const SizedBox(height: 8),
              const Text('正在更新系统通知状态…'),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => context.push('/settings'),
              icon: const Icon(Icons.settings_outlined),
              label: const Text('前往设置'),
            ),
            if (state.error == '通知取消失败，现有系统通知可能仍会送达，请重试') ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey('reminder-retry-cancel-notifications'),
                onPressed: state.busy ? null : controller.refresh,
                icon: const Icon(Icons.refresh),
                label: const Text('重试取消系统通知'),
              ),
            ],
          ] else ...[
            Text(state.granted ? '系统通知已开启' : '开启通知，在合适的日子收到提醒'),
            const SizedBox(height: 12),
            if (state.granted)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: state.busy ? null : controller.refresh,
                    icon: const Icon(Icons.refresh),
                    label: const Text('刷新通知状态'),
                  ),
                  TextButton.icon(
                    onPressed: () => context.push('/settings'),
                    icon: const Icon(Icons.schedule, size: 18),
                    label: const Text('调整通知时间'),
                  ),
                ],
              )
            else
              FilledButton.icon(
                onPressed: state.busy ? null : controller.enable,
                icon: state.busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.notifications_active_outlined),
                label: const Text('开启系统通知'),
              ),
            if (!state.granted || state.error != null) ...[
              const SizedBox(height: 12),
              const Text('如未收到通知，请前往系统设置允许本应用发送通知，并检查电池优化与后台运行限制。'),
            ],
          ],
          if (state.error != null &&
              state.supported &&
              !settings.isLoading &&
              !settings.hasError &&
              settings.hasValue) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                state.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

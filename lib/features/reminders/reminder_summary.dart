import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/colors.dart';
import '../../core/widgets/overdue_pulse.dart';
import '../../data/db/web_database_options.dart';
import '../../data/models/reminder_schedule.dart';
import '../../data/providers.dart';
import '../record/record_sheet.dart';
import 'reminder_providers.dart';

class ReminderSummary extends ConsumerWidget {
  const ReminderSummary({required this.catId, super.key});

  final String catId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = CreamPalette.of(Theme.of(context).brightness);
    final now = ref.watch(reminderClockProvider);
    final schedule = ref.watch(reminderScheduleProvider);
    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 4,
              children: [
                Text('提醒待办', style: Theme.of(context).textTheme.titleMedium),
                TextButton.icon(
                  onPressed: () => context.push(
                    '/reminders?catId=${Uri.encodeComponent(catId)}',
                  ),
                  icon: const Icon(Icons.notifications_none, size: 18),
                  label: const Text('管理提醒'),
                ),
              ],
            ),
            schedule.when(
              skipLoadingOnRefresh: false,
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 12),
                    Expanded(child: Text('正在读取提醒')),
                  ],
                ),
              ),
              error: (error, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    error is WebPersistenceUnavailable
                        ? error.message
                        : '提醒暂时读取失败',
                  ),
                  TextButton(
                    onPressed: () {
                      if (error is WebPersistenceUnavailable) {
                        ref.invalidate(databaseProvider);
                      }
                      ref.invalidate(reminderScheduleProvider);
                    },
                    child: const Text('重试'),
                  ),
                ],
              ),
              data: (entries) {
                final local =
                    entries
                        .where((entry) => entry.catId == catId && entry.isValid)
                        .toList()
                      ..sort(_compareDueDates);
                final actionable = local
                    .where((entry) => entry.isActionable(now))
                    .toList();
                if (actionable.isEmpty) {
                  final next = local
                      .where((entry) => entry.dueAt != null)
                      .firstOrNull;
                  final String message;
                  if (next != null) {
                    message = '下一项：${next.type.label}，${_dueStatus(next, now)}';
                  } else if (local.isNotEmpty) {
                    message = '记录第一次后，将开始计算到期时间';
                  } else {
                    message = '还没有开启提醒';
                  }
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      message,
                      style: TextStyle(color: palette.textSecondary),
                    ),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final entry in actionable.take(3))
                      OverduePulse(
                        color: palette.overdue,
                        active: (entry.daysRemaining(now) ?? 0) < 0,
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          minVerticalPadding: 10,
                          leading: Icon(
                            entry.type.icon,
                            color: (entry.daysRemaining(now) ?? 0) < 0
                                ? palette.overdue
                                : Theme.of(context).colorScheme.primary,
                          ),
                          title: Text(entry.type.label),
                          subtitle: Text('${_dueStatus(entry, now)} · 轻点记录'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => showRecordSheet(
                            context,
                            catId: catId,
                            type: entry.type,
                          ),
                        ),
                      ),
                    if (actionable.length > 3)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          '还有 ${actionable.length - 3} 项待办，可在管理提醒中查看',
                          style: TextStyle(color: palette.textSecondary),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

int _compareDueDates(ReminderScheduleEntry a, ReminderScheduleEntry b) {
  final aDue = a.dueAt;
  final bDue = b.dueAt;
  if (aDue == null && bDue != null) return 1;
  if (aDue != null && bDue == null) return -1;
  final due = aDue == null ? 0 : aDue.compareTo(bDue!);
  return due != 0 ? due : a.type.index.compareTo(b.type.index);
}

String _dueStatus(ReminderScheduleEntry entry, DateTime now) {
  final remaining = entry.daysRemaining(now);
  if (remaining == null) return '尚未记录';
  if (remaining < 0) return '已逾期 ${-remaining} 天';
  if (remaining == 0) return '今天到期';
  return '还有 $remaining 天到期';
}

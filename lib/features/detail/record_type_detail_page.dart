import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/utils/date_x.dart';
import '../../core/widgets/paw_toast.dart';
import '../../data/db/database.dart';
import '../../data/db/web_database_options.dart';
import '../../data/models/record_statistics.dart';
import '../../data/models/record_type.dart';
import '../../data/providers.dart';
import '../cat/cat_profile_page.dart';
import '../cat/widgets/page_status.dart';
import '../cat/widgets/record_timeline.dart';
import '../record/record_sheet.dart';
import '../reminders/reminder_rule_editor.dart';
import 'record_detail_sheet.dart';
import 'record_type_detail_provider.dart';
import 'widgets/statistics_panel.dart';

class RecordTypeDetailPage extends ConsumerStatefulWidget {
  const RecordTypeDetailPage({
    required this.catId,
    required this.type,
    super.key,
  });
  final String catId;
  final RecordType type;
  @override
  ConsumerState<RecordTypeDetailPage> createState() =>
      _RecordTypeDetailPageState();
}

class _RecordTypeDetailPageState extends ConsumerState<RecordTypeDetailPage> {
  bool _queued = false;
  RecordTypeDetailKey get _key => (catId: widget.catId, type: widget.type);

  void _loadMore({bool explicit = false}) {
    final history = ref.read(recordTypeHistoryProvider(_key));
    if (history.isLoading ||
        history.hasError ||
        history.value?.hasMore != true) {
      return;
    }
    ref
        .read(recordTypeHistoryLimitProvider(_key).notifier)
        .loadMore(explicit: explicit);
  }

  bool _onScroll(ScrollNotification event) {
    if (event.depth != 0 || event.metrics.extentAfter > 300 || _queued) {
      return false;
    }
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (mounted) _loadMore();
    });
    return false;
  }

  void _add(BuildContext themedContext) {
    double? lastNumericValue;
    if (widget.type.numeric != null) {
      final RecordStatistics? stats = ref
          .read(recordTypeStatisticsProvider(_key))
          .value;
      if (stats is NumericStatistics) {
        lastNumericValue = stats.latest;
      }
      lastNumericValue ??= ref
          .read(recordTypeHistoryProvider(_key))
          .value
          ?.records
          .firstOrNull
          ?.numericValue;
    }
    showRecordSheet(
      themedContext,
      catId: widget.catId,
      type: widget.type,
      lastNumericValue: lastNumericValue,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cat = ref.watch(catProvider(widget.catId));
    final brightness = Theme.of(context).brightness;
    final accent = catThemeColor(
      cat.value?.themeColorIndex ?? 0,
      isDark: brightness == Brightness.dark,
    );
    return Theme(
      data: buildAppTheme(brightness: brightness, accent: accent),
      child: Builder(
        builder: (BuildContext themedContext) => Scaffold(
          appBar: AppBar(
            title: Text('${widget.type.label}历史'),
            leading: IconButton(
              tooltip: '返回首页',
              onPressed: () {
                if (themedContext.canPop()) {
                  themedContext.pop();
                } else {
                  themedContext.go('/');
                }
              },
              icon: const Icon(Icons.arrow_back),
            ),
          ),
          body: cat.when(
            loading: () => const SectionLoading(),
            error: (error, _) => PageStatus(
              message: error is WebPersistenceUnavailable
                  ? error.message
                  : '暂时无法读取猫咪档案',
              onRetry: () {
                if (error is WebPersistenceUnavailable) {
                  ref.invalidate(databaseProvider);
                }
                ref.invalidate(catProvider(widget.catId));
              },
            ),
            data: (cat) {
              if (cat == null) return const PageStatus(message: '找不到这只猫咪');
              final history = ref.watch(recordTypeHistoryProvider(_key));
              final statistics = ref.watch(recordTypeStatisticsProvider(_key));
              return Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _onScroll,
                    child: CustomScrollView(
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                          sliver: SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  cat.name,
                                  style: Theme.of(
                                    themedContext,
                                  ).textTheme.bodySmall,
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 16,
                                  runSpacing: 12,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      widget.type.label,
                                      style: Theme.of(
                                        themedContext,
                                      ).textTheme.headlineMedium,
                                    ),
                                    FilledButton.icon(
                                      onPressed: () => _add(themedContext),
                                      icon: const Icon(Icons.add),
                                      label: const Text('新增记录'),
                                    ),
                                  ],
                                ),
                                if (history.value?.records.isNotEmpty == true)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 12),
                                    child: Text(
                                      '最近一次 · ${history.value!.records.first.primarySummary}',
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                if (widget.type.display ==
                                    TileDisplayKind.schedule) ...[
                                  const SizedBox(height: 18),
                                  _DetailReminderCard(
                                    catId: cat.id,
                                    type: widget.type,
                                    latestOccurredAt: history
                                        .value
                                        ?.records
                                        .firstOrNull
                                        ?.occurredAt,
                                  ),
                                ],
                                const SizedBox(height: 20),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(20),
                                  decoration: BoxDecoration(
                                    color: Theme.of(
                                      themedContext,
                                    ).colorScheme.surface,
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (widget.type.numeric != null) ...[
                                        HistoryRangeSelector(
                                          value: ref.watch(
                                            recordTypeRangeProvider(_key),
                                          ),
                                          onChanged: (range) => ref
                                              .read(
                                                recordTypeRangeProvider(
                                                  _key,
                                                ).notifier,
                                              )
                                              .select(range),
                                        ),
                                        const SizedBox(height: 20),
                                      ],
                                      statistics.when(
                                        loading: () => const SectionLoading(),
                                        error: (_, _) => SectionError(
                                          onRetry: () => ref.invalidate(
                                            recordTypeStatisticsProvider(_key),
                                          ),
                                        ),
                                        data: (stats) => StatisticsPanel(
                                          statistics: stats,
                                          type: widget.type,
                                          accent: accent,
                                          onAddRecord: () =>
                                              _add(themedContext),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 28),
                                Text(
                                  '全部记录',
                                  style: Theme.of(
                                    themedContext,
                                  ).textTheme.titleLarge,
                                ),
                              ],
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                          sliver: history.when(
                            skipLoadingOnReload: true,
                            loading: () => const SliverToBoxAdapter(
                              child: SectionLoading(),
                            ),
                            error: (_, _) => SliverToBoxAdapter(
                              child: SectionError(
                                onRetry: () => ref.invalidate(
                                  recordTypeHistoryProvider(_key),
                                ),
                              ),
                            ),
                            data: (window) => RecordTimeline(
                              window: window,
                              onLoadMore: () => _loadMore(explicit: true),
                              onOpenRecord: (record) => showRecordDetailSheet(
                                themedContext,
                                record: record,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _DetailReminderCard extends ConsumerWidget {
  const _DetailReminderCard({
    required this.catId,
    required this.type,
    required this.latestOccurredAt,
  });

  final String catId;
  final RecordType type;
  final DateTime? latestOccurredAt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<ReminderRule?> ruleAsync = ref.watch(
      tileRuleProvider((catId: catId, type: type)),
    );
    final DateTime today = ref.watch(localDayProvider);
    final int totalCats = math.max(1, ref.watch(catsProvider).value?.length ?? 1);
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);
    final ReminderRule? rule = ruleAsync.value;
    final bool enabled = rule?.enabled ?? false;
    final int interval = rule?.intervalDays ?? type.recommendedIntervalDays;
    final int advance = rule?.advanceDays ?? math.min(3, interval);

    final String subtitle;
    Color subtitleColor = palette.textSecondary;
    if (ruleAsync.isLoading && !ruleAsync.hasValue) {
      subtitle = '正在读取周期设置…';
    } else if (ruleAsync.hasError) {
      subtitle = '暂时无法读取周期设置';
    } else if (!enabled) {
      subtitle = '提醒已关闭 · 保留周期每 $interval 天';
    } else if (latestOccurredAt == null) {
      subtitle = '每 $interval 天 · 提前 $advance 天 · 记下第一次后开始倒计时';
    } else {
      final DateTime localLatest = latestOccurredAt!.toLocal();
      final DateTime due = DateTime(
        localLatest.year,
        localLatest.month,
        localLatest.day + interval,
      );
      final int remaining = daysBetween(today, due);
      final String dueStr = DateFormat('yyyy/M/d').format(due);
      final String timing = remaining < 0
          ? '已逾期 ${-remaining} 天'
          : remaining == 0
          ? '今天到期'
          : '还有 $remaining 天到期';
      subtitle = '每 $interval 天 · 提前 $advance 天\n下次到期 $dueStr（$timing）';
      if (remaining <= advance) {
        subtitleColor = remaining < 0
            ? palette.overdue
            : Theme.of(context).colorScheme.primary;
      }
    }

    return Material(
      key: const ValueKey<String>('detail-reminder-card'),
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
        child: Row(
          children: <Widget>[
            Icon(
              enabled
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_off_outlined,
              color: enabled
                  ? Theme.of(context).colorScheme.primary
                  : palette.textTertiary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '提醒与周期',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: subtitleColor),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              key: const ValueKey<String>('detail-edit-reminder'),
              onPressed: () async {
                final bool? saved = await showReminderRuleEditor(
                  context,
                  catId: catId,
                  type: type,
                  rule: rule,
                  latestOccurredAt: latestOccurredAt,
                  totalCatCount: totalCats,
                );
                if (saved == true && context.mounted) {
                  showPawToast(context, '已更新${type.label}周期设置');
                }
              },
              child: const Text('调整周期'),
            ),
          ],
        ),
      ),
    );
  }
}

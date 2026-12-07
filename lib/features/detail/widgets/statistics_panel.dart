import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../data/models/record_statistics.dart';
import '../../../data/models/record_type.dart';
import '../../cat/widgets/weight_chart.dart';

class StatisticsPanel extends StatelessWidget {
  const StatisticsPanel({
    required this.statistics,
    required this.type,
    required this.accent,
    required this.onAddRecord,
    super.key,
  });
  final RecordStatistics statistics;
  final RecordType type;
  final Color accent;
  final VoidCallback onAddRecord;

  @override
  Widget build(BuildContext context) => switch (statistics) {
    final NumericStatistics stats => WeightChart(
      statistics: stats,
      accent: accent,
      label: type.label,
      unit: type.numeric!.unit,
      onAddRecord: onAddRecord,
    ),
    final FrequencyStatistics stats => _FrequencyPanel(
      stats: stats,
      accent: accent,
    ),
    final CategoricalStatistics stats => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FrequencyPanel(stats: stats.activity, accent: accent),
        if (stats.distribution.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text('类型分布', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          for (final category in stats.distribution)
            _CountBar(
              label: category.label,
              count: category.count,
              accent: accent,
              maximum: stats.distribution.map((c) => c.count).reduce(math.max),
            ),
        ],
      ],
    ),
  };
}

class _FrequencyPanel extends StatelessWidget {
  const _FrequencyPanel({required this.stats, required this.accent});
  final FrequencyStatistics stats;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final total = stats.months.fold(0, (sum, month) => sum + month.count);
    if (total == 0) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Text('近 12 个月还没有记录'),
      );
    }
    final max = stats.months.map((m) => m.count).reduce(math.max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '近 12 个月 · $total 次',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (stats.latestAt != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '最近一次 ${DateFormat('yyyy/M/d').format(stats.latestAt!.toLocal())}',
            ),
          ),
        if (stats.averageIntervalDays != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '平均间隔 ${stats.averageIntervalDays!.toStringAsFixed(1)} 天',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 20),
        for (final month in stats.months)
          _CountBar(
            label: DateFormat('yyyy/MM').format(month.month),
            count: month.count,
            maximum: max,
            accent: accent,
          ),
      ],
    );
  }
}

class _CountBar extends StatelessWidget {
  const _CountBar({
    required this.label,
    required this.count,
    required this.maximum,
    required this.accent,
  });
  final String label;
  final int count;
  final int maximum;
  final Color accent;
  @override
  Widget build(BuildContext context) => Semantics(
    label: '$label，$count 次',
    excludeSemantics: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 72, maxWidth: 112),
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: maximum == 0 ? 0 : count / maximum,
                minHeight: 8,
                color: accent,
                backgroundColor: accent.withValues(alpha: .1),
              ),
            ),
          ),
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 36),
            child: Text(
              '$count',
              maxLines: 1,
              softWrap: false,
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    ),
  );
}

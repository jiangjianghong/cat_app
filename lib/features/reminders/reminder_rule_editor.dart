import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/theme/colors.dart';
import '../../core/utils/date_x.dart';
import '../../data/db/database.dart';
import '../../data/models/record_type.dart';
import '../../data/providers.dart';
import 'reminder_providers.dart';

/// 打开提醒周期编辑弹层（可在提醒页、单类型详情页、快捷录入弹层中复用）。
///
/// 返回 `true` 表示已成功保存。
Future<bool?> showReminderRuleEditor(
  BuildContext context, {
  required String catId,
  required RecordType type,
  ReminderRule? rule,
  bool? initialEnabled,
  DateTime? latestOccurredAt,
  int totalCatCount = 1,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  enableDrag: false,
  showDragHandle: false,
  useSafeArea: true,
  builder: (_) => ReminderRuleEditorSheet(
    catId: catId,
    type: type,
    rule: rule,
    enabled: initialEnabled ?? rule?.enabled ?? true,
    latestOccurredAt: latestOccurredAt,
    totalCatCount: totalCatCount,
  ),
);

/// 周期提醒配置弹层：支持常用周期预设、提前提醒预设、下次到期实时预览、
/// 恢复默认以及多猫同步应用。
class ReminderRuleEditorSheet extends ConsumerStatefulWidget {
  const ReminderRuleEditorSheet({
    required this.catId,
    required this.type,
    required this.rule,
    required this.enabled,
    this.latestOccurredAt,
    this.totalCatCount = 1,
    super.key,
  });

  final String catId;
  final RecordType type;
  final ReminderRule? rule;
  final bool enabled;
  final DateTime? latestOccurredAt;
  final int totalCatCount;

  @override
  ConsumerState<ReminderRuleEditorSheet> createState() =>
      _ReminderRuleEditorSheetState();
}

class _ReminderRuleEditorSheetState
    extends ConsumerState<ReminderRuleEditorSheet> {
  static const List<int> _advancePresets = <int>[0, 1, 3, 7];

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _interval;
  late final TextEditingController _advance;
  late bool _enabled = widget.enabled;
  bool _applyToAllCats = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final int interval =
        widget.rule?.intervalDays ?? widget.type.recommendedIntervalDays;
    final int advance = widget.rule?.advanceDays ?? math.min(3, interval);
    _interval = TextEditingController(text: '$interval')
      ..addListener(_onInputChanged);
    _advance = TextEditingController(text: '$advance')
      ..addListener(_onInputChanged);
  }

  void _onInputChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _interval.removeListener(_onInputChanged);
    _advance.removeListener(_onInputChanged);
    _interval.dispose();
    _advance.dispose();
    super.dispose();
  }

  int? get _parsedInterval => int.tryParse(_interval.text.trim());
  int? get _parsedAdvance => int.tryParse(_advance.text.trim());

  void _selectInterval(int days) {
    if (_saving) return;
    _interval.text = '$days';
    final int? currentAdvance = _parsedAdvance;
    if (currentAdvance != null && currentAdvance > days) {
      _advance.text = '$days';
    }
    setState(() => _error = null);
  }

  void _selectAdvance(int days) {
    if (_saving) return;
    _advance.text = '$days';
    setState(() => _error = null);
  }

  void _restoreDefaults() {
    if (_saving) return;
    final int defaultInterval = widget.type.recommendedIntervalDays;
    final int defaultAdvance = math.min(3, defaultInterval);
    _interval.text = '$defaultInterval';
    _advance.text = '$defaultAdvance';
    setState(() => _error = null);
  }

  String _formatIntervalChip(int days) {
    if (days == 365) return '365 天（1 年）';
    if (days == 180) return '180 天（半年）';
    if (days == 90) return '90 天（3 月）';
    if (days == 60) return '60 天（2 月）';
    if (days == 30) return '30 天（1 月）';
    if (days == 14) return '14 天（2 周）';
    if (days == 7) return '7 天（1 周）';
    return '$days 天';
  }

  String _formatAdvanceChip(int days) => days == 0 ? '当天' : '提前 $days 天';

  Widget? _buildDuePreview(BuildContext context, CreamPalette palette) {
    final int? interval = _parsedInterval;
    if (interval == null || interval < 1 || interval > 3650) return null;
    final DateTime? latest = widget.latestOccurredAt?.toLocal();
    final DateTime now = ref.watch(reminderClockProvider).toLocal();
    final String text;
    final Color tone;
    if (!_enabled) {
      text = '提醒已关闭；仍会保留每 $interval 天的周期配置，开启后立即生效。';
      tone = palette.textSecondary;
    } else if (latest == null) {
      text = '尚未有${widget.type.label}记录；记下第一次后，将按每 $interval 天自动推算到期日。';
      tone = palette.textSecondary;
    } else {
      final DateTime due = DateTime(
        latest.year,
        latest.month,
        latest.day + interval,
      );
      final int remaining = daysBetween(now, due);
      final String dueStr = DateFormat('yyyy/M/d').format(due);
      final String timing = remaining < 0
          ? '已逾期 ${-remaining} 天'
          : remaining == 0
          ? '今天到期'
          : '还有 $remaining 天到期';
      text = '按当前周期预览：下次到期 $dueStr（$timing）';
      tone = remaining < 0 ? palette.overdue : Theme.of(context).colorScheme.primary;
    }
    return Container(
      key: const ValueKey<String>('reminder-due-preview'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: palette.surfaceVariant,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.event_available_outlined, size: 18, color: tone),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: tone),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);
    final int? parsedInterval = _parsedInterval;
    final int? parsedAdvance = _parsedAdvance;
    final List<int> intervalPresets = widget.type.intervalPresets;
    final int defaultInterval = widget.type.recommendedIntervalDays;
    final int defaultAdvance = math.min(3, defaultInterval);
    final bool isDefault =
        parsedInterval == defaultInterval && parsedAdvance == defaultAdvance;
    final Widget? preview = _buildDuePreview(context, palette);

    return PopScope(
      canPop: !_saving,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          24,
          24,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(
                    widget.type.icon,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${widget.type.label}提醒',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (!isDefault)
                    TextButton(
                      key: const ValueKey<String>('reminder-reset-default'),
                      onPressed: _saving ? null : _restoreDefaults,
                      child: const Text('恢复默认'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('启用提醒'),
                value: _enabled,
                onChanged: _saving
                    ? null
                    : (bool value) => setState(() => _enabled = value),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey<String>('reminder-interval'),
                controller: _interval,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '周期（天）',
                  helperText: '1–3650 天，从最近一次记录开始计算',
                  helperMaxLines: 3,
                  errorMaxLines: 3,
                  border: OutlineInputBorder(),
                ),
                validator: (String? value) {
                  final int? days = int.tryParse(value?.trim() ?? '');
                  return days == null || days < 1 || days > 3650
                      ? '请输入 1–3650 的整数天数'
                      : null;
                },
              ),
              if (intervalPresets.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: <Widget>[
                    for (final int days in intervalPresets)
                      ChoiceChip(
                        key: ValueKey<String>('reminder-interval-preset-$days'),
                        label: Text(_formatIntervalChip(days)),
                        selected: parsedInterval == days,
                        onSelected: _saving
                            ? null
                            : (_) => _selectInterval(days),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 18),
              TextFormField(
                key: const ValueKey<String>('reminder-advance'),
                controller: _advance,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '提前提醒（天）',
                  helperText: '0 表示到期当天提醒',
                  helperMaxLines: 3,
                  errorMaxLines: 3,
                  border: OutlineInputBorder(),
                ),
                validator: (String? value) {
                  final int? days = int.tryParse(value?.trim() ?? '');
                  final int? interval = int.tryParse(_interval.text.trim());
                  return days == null ||
                          days < 0 ||
                          interval == null ||
                          days > interval
                      ? '提前天数须为 0–周期天数的整数'
                      : null;
                },
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: <Widget>[
                  for (final int days in _advancePresets)
                    if (parsedInterval == null || days <= parsedInterval)
                      ChoiceChip(
                        key: ValueKey<String>('reminder-advance-preset-$days'),
                        label: Text(_formatAdvanceChip(days)),
                        selected: parsedAdvance == days,
                        onSelected: _saving
                            ? null
                            : (_) => _selectAdvance(days),
                      ),
                ],
              ),
              if (preview != null) ...<Widget>[
                const SizedBox(height: 16),
                preview,
              ],
              if (widget.totalCatCount > 1) ...<Widget>[
                const SizedBox(height: 12),
                CheckboxListTile(
                  key: const ValueKey<String>('reminder-apply-all-cats'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text('同步应用到全部 ${widget.totalCatCount} 只猫咪'),
                  subtitle: Text(
                    '统一将所有猫咪的${widget.type.label}设为相同周期与开关状态',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                  value: _applyToAllCats,
                  onChanged: _saving
                      ? null
                      : (bool? value) =>
                            setState(() => _applyToAllCats = value ?? false),
                ),
              ],
              const SizedBox(height: 12),
              const Text('关闭提醒后仍可保存周期，开启时会继续使用这份配置。'),
              if (_error != null) ...<Widget>[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check),
                label: Text(_saving ? '保存中…' : '保存提醒'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final int intervalDays = int.parse(_interval.text.trim());
    final int advanceDays = int.parse(_advance.text.trim());
    try {
      final repo = ref.read(reminderRepositoryProvider);
      if (_applyToAllCats && widget.totalCatCount > 1) {
        await repo.upsertForAllCats(
          type: widget.type,
          intervalDays: intervalDays,
          enabled: _enabled,
          advanceDays: advanceDays,
        );
      } else {
        await repo.upsert(
          catId: widget.catId,
          type: widget.type,
          intervalDays: intervalDays,
          enabled: _enabled,
          advanceDays: advanceDays,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on Object {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '保存失败，配置已保留，请重试';
        });
      }
    }
  }
}

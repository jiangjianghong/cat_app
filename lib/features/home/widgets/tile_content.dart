import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/motion.dart';
import '../../../core/utils/date_x.dart';
import '../../../core/widgets/progress_ring.dart';
import '../../../data/models/record_type.dart';
import '../../../data/models/tile_state.dart';

/// 磁贴的内容区。按 [TileState] 的 sealed 分支渲染。
///
/// [state] 为 null 表示底层数据还在加载，渲染占位骨架。
class TileContent extends StatelessWidget {
  const TileContent({
    required this.type,
    required this.state,
    required this.accent,
    this.isWide = false,
    super.key,
  });

  final RecordType type;
  final TileState? state;
  final Color accent;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(type.icon, size: 18, color: accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                type.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: palette.textSecondary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        // Expanded 让内容区吃掉剩余高度，配合 FittedBox 的 scaleDown：
        // 窄磁贴上放不下的大字号会等比缩小，而不是抛 RenderFlex overflow。
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: _body(context, palette),
          ),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, CreamPalette palette) {
    return switch (state) {
      null => _Skeleton(palette: palette),
      TileEmpty() => _Empty(palette: palette),
      final TileValue v => _Value(value: v, palette: palette, isWide: isWide),
      final TileElapsed e => _Elapsed(state: e, palette: palette),
      final TileCountdown c =>
        _Countdown(state: c, palette: palette, accent: accent),
    };
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton({required this.palette});

  final CreamPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 72,
      height: 26,
      decoration: BoxDecoration(
        color: palette.surfaceVariant,
        borderRadius: BorderRadius.circular(8),
      ),
    ).animate(onPlay: (AnimationController c) => c.repeat()).shimmer(
          duration: const Duration(milliseconds: 1400),
          color: palette.divider,
        );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.palette});

  final CreamPalette palette;

  @override
  Widget build(BuildContext context) {
    // 不编造「0 天」或假倒计时——没记过就明说没记过。
    return Text(
      '还没记过\n点击添加',
      style: TextStyle(
        fontSize: 13,
        height: 1.4,
        color: palette.textTertiary,
      ),
    );
  }
}

class _Value extends StatelessWidget {
  const _Value({
    required this.value,
    required this.palette,
    required this.isWide,
  });

  final TileValue value;
  final CreamPalette palette;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final double? delta = value.delta;

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: <Widget>[
        Text(
          value.value.toStringAsFixed(1),
          style: TextStyle(
            fontSize: isWide ? 34 : 26,
            fontWeight: FontWeight.w600,
            color: palette.textPrimary,
            // 等宽数字，数值变化时不会左右抖
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 4),
        Text(
          value.unit,
          style: TextStyle(fontSize: 13, color: palette.textSecondary),
        ),
        if (delta != null && delta.abs() >= 0.05) ...<Widget>[
          const SizedBox(width: 10),
          Icon(
            delta > 0 ? Icons.trending_up : Icons.trending_down,
            size: 15,
            color: palette.textSecondary,
          ),
          const SizedBox(width: 2),
          Text(
            '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(1)}',
            style: TextStyle(fontSize: 12, color: palette.textSecondary),
          ),
        ],
      ],
    );
  }
}

class _Elapsed extends StatelessWidget {
  const _Elapsed({required this.state, required this.palette});

  final TileElapsed state;
  final CreamPalette palette;

  @override
  Widget build(BuildContext context) {
    return Text(
      formatElapsed(state.occurredAt, DateTime.now()),
      style: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: palette.textPrimary,
      ),
    );
  }
}

class _Countdown extends StatelessWidget {
  const _Countdown({
    required this.state,
    required this.palette,
    required this.accent,
  });

  final TileCountdown state;
  final CreamPalette palette;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final bool overdue = state.isOverdue;
    final Color tone = overdue ? palette.overdue : accent;

    final Widget label = Text(
      formatCountdown(state.daysRemaining),
      style: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: overdue ? palette.overdue : palette.textPrimary,
      ),
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        ProgressRing(
          progress: state.progress,
          color: tone,
          trackColor: palette.surfaceVariant,
        ),
        const SizedBox(width: 12),
        // 逾期用柔和呼吸而非闪烁红字——提醒，不制造焦虑
        if (overdue)
          label
              .animate(
                onPlay: (AnimationController c) => c.repeat(reverse: true),
              )
              .fade(
                begin: 0.55,
                end: 1,
                duration: AppDurations.breath,
                curve: AppCurves.gentle,
              )
        else
          label,
      ],
    );
  }
}

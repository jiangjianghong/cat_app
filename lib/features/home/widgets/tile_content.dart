import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/motion.dart';
import '../../../core/utils/date_x.dart';
import '../../../core/widgets/progress_ring.dart';
import '../../../core/widgets/rolling_text.dart';
import '../../../data/models/record_type.dart';
import '../../../data/models/tile_state.dart';
import 'weight_sparkline.dart';

/// 磁贴的内容区。按 [TileState] 的 sealed 分支渲染。
///
/// [state] 为 null 表示底层数据还在加载，渲染占位骨架。
class TileContent extends StatelessWidget {
  const TileContent({
    required this.type,
    required this.state,
    required this.accent,
    this.isWide = false,
    this.weightTrend = const <WeightTrendPoint>[],
    this.error,
    this.trendError,
    this.reserveHistorySpace = false,
    super.key,
  });

  final RecordType type;
  final TileState? state;
  final Color accent;
  final bool isWide;
  final List<WeightTrendPoint> weightTrend;
  final Object? error;
  final Object? trendError;
  final bool reserveHistorySpace;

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
            if (reserveHistorySpace) const SizedBox(width: 26),
          ],
        ),
        const SizedBox(height: 8),
        // Expanded 让内容区吃掉剩余高度，配合 FittedBox 的 scaleDown：
        // 窄磁贴上放不下的大字号会等比缩小，而不是抛 RenderFlex overflow。
        Expanded(child: _content(context, palette)),
      ],
    );
  }

  Widget _content(BuildContext context, CreamPalette palette) {
    final Widget body = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: _body(context, palette),
    );
    if (error != null || state is! TileValue || type != RecordType.weight) {
      return body;
    }
    if (trendError != null) {
      return LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          if (constraints.maxHeight < 40) return body;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: body),
              Text(
                '趋势加载失败',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10, color: palette.textTertiary),
              ),
            ],
          );
        },
      );
    }
    if (weightTrend.isEmpty) return body;
    if (isWide) {
      return LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          if (constraints.maxWidth < 168) return body;
          final double chartHeight = math.min(
            46,
            math.max(24, constraints.maxHeight),
          );
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * 0.44,
                ),
                child: body,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: WeightSparkline(
                  points: weightTrend,
                  color: accent,
                  height: chartHeight,
                ),
              ),
            ],
          );
        },
      );
    }
    final Widget chart = WeightSparkline(
      points: weightTrend,
      color: accent,
      height: 18,
    );
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        if (constraints.maxHeight < 42) return body;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(child: body),
            const SizedBox(height: 2),
            chart,
          ],
        );
      },
    );
  }

  Widget _body(BuildContext context, CreamPalette palette) {
    if (error != null) {
      return Text(
        '数据加载失败',
        style: TextStyle(fontSize: 13, color: palette.textSecondary),
      );
    }
    return switch (state) {
      null => _Skeleton(palette: palette),
      TileEmpty() => _Empty(palette: palette),
      final TileValue v => _Value(value: v, palette: palette, isWide: isWide),
      final TileElapsed e => _Elapsed(state: e, palette: palette),
      final TileCountdown c => _Countdown(
        state: c,
        palette: palette,
        accent: accent,
      ),
    };
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton({required this.palette});

  final CreamPalette palette;

  @override
  Widget build(BuildContext context) {
    final Widget skeleton = Container(
      width: 72,
      height: 26,
      decoration: BoxDecoration(
        color: palette.surfaceVariant,
        borderRadius: BorderRadius.circular(8),
      ),
    );
    return _TileBreath(child: skeleton);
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
      style: TextStyle(fontSize: 13, height: 1.4, color: palette.textTertiary),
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
        RollingText(
          text: value.value.toStringAsFixed(1),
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
          RollingText(
            text: '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(1)}',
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
    return RollingText(
      text: formatElapsedDays(state.daysSince),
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

    final Widget label = RollingText(
      text: formatCountdown(state.daysRemaining),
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
        // Keep the wrapper mounted when crossing the due date, preserving the
        // numeric wheel while switching between remaining/overdue wording.
        _TileBreath(active: overdue, child: label),
      ],
    );
  }
}

class _TileBreath extends StatefulWidget {
  const _TileBreath({required this.child, this.active = true});

  final Widget child;
  final bool active;

  @override
  State<_TileBreath> createState() => _TileBreathState();
}

class _TileBreathState extends State<_TileBreath>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: AppDurations.breath,
  );
  bool _enabled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(covariant _TileBreath oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.active && _enabled) {
      if (!_breath.isAnimating) _breath.repeat(reverse: true);
    } else {
      _breath.stop();
      _breath.value = 1;
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: FadeTransition(
      opacity: _breath.drive(
        Tween<double>(
          begin: 0.55,
          end: 1,
        ).chain(CurveTween(curve: AppCurves.gentle)),
      ),
      child: widget.child,
    ),
  );
}

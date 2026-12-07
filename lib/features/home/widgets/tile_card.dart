import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/motion.dart';
import '../../../core/theme/shapes.dart';
import '../../../core/widgets/cream_card.dart';
import '../../../data/db/database.dart';
import '../../../data/models/enums.dart';
import '../../../data/models/record_type.dart';
import '../../../data/models/tile_state.dart';
import '../../../data/providers.dart';
import 'tile_content.dart';
import 'tile_display_batch.dart';
import 'weight_sparkline.dart';

typedef TileRecordOpener =
    void Function({
      required String catId,
      required RecordType type,
      required Rect sourceRect,
    });

typedef TileHistoryOpener =
    void Function({required String catId, required RecordType type});

/// 抖动幅度：±0.8°。再大就从「等着被整理」变成「坏了」。
const double _kJiggleRadians = 0.8 * math.pi / 180;

/// 抖动那一层的标记。断言「有没有在抖」比去读 Matrix4 稳：
/// 某个相位上正弦值恰好为 0 时读矩阵会误判成「没抖」。
const Key kJiggleKey = ValueKey<String>('tile-jiggle');

/// 首页的一块磁贴。
///
/// 编辑态多做三件事：轻微抖动、右上角冒出 ✕、双击换尺寸。
class TileCard extends ConsumerStatefulWidget {
  const TileCard({
    required this.tile,
    required this.accent,
    required this.editing,
    required this.jiggle,
    this.onOpenRecord,
    this.onOpenHistory,
    this.onRemove,
    this.onToggleSize,
    this.reduceMotion = false,
    this.displayData,
    this.jigglePhase,
    super.key,
  }) : assert(jigglePhase == null || (jigglePhase >= 0 && jigglePhase < 1));

  final Tile tile;
  final Color accent;
  final bool editing;

  /// 父级单个 controller 驱动全部磁贴的抖动，避免每块一个 controller。
  final Animation<double> jiggle;

  final TileRecordOpener? onOpenRecord;
  final TileHistoryOpener? onOpenHistory;

  /// 离场动画播完后才回调，由父级去落库。
  ///
  /// 返回值是「落库成功了没」。返回 false 时本 widget 会把已经缩到 0 的磁贴
  /// 还原成可见——不还原就会留下一块看不见却占着格子的幽灵磁贴。
  final Future<bool> Function()? onRemove;

  final VoidCallback? onToggleSize;
  final bool reduceMotion;

  /// A completed dashboard batch keeps matching value widgets mounted across
  /// cat changes. Without a batch this card subscribes to its own real streams.
  final TileDisplayData? displayData;

  /// Optional initial phase for deterministic previews and tests. Otherwise
  /// each mounted instance chooses a random phase and keeps it across rebuilds.
  final double? jigglePhase;

  @override
  ConsumerState<TileCard> createState() => _TileCardState();
}

class _TileCardState extends ConsumerState<TileCard>
    with TickerProviderStateMixin {
  late final AnimationController _exit = AnimationController(
    vsync: this,
    duration: AppDurations.normal,
  );
  late final AnimationController _warm = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );
  bool _motionEnabled = false;
  bool _disposed = false;
  bool _removing = false;
  int? _pressedPointer;
  Offset? _pressOrigin;
  late final double _jigglePhase;
  final GlobalKey _cardBodyKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _jigglePhase = widget.jigglePhase ?? math.Random().nextDouble();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateMotion();
  }

  @override
  void didUpdateWidget(covariant TileCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateMotion();
    if (oldWidget.tile.id != widget.tile.id ||
        oldWidget.tile.catId != widget.tile.catId) {
      _exit.value = 0;
      _warm.value = 0;
      _removing = false;
      _pressedPointer = null;
      _pressOrigin = null;
    }
  }

  void _updateMotion() {
    _motionEnabled =
        !widget.reduceMotion &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (!_motionEnabled) {
      _warm.value = 0;
      _pressedPointer = null;
      _pressOrigin = null;
      if (_exit.isAnimating) {
        _exit.value = _exit.status == AnimationStatus.reverse ? 0 : 1;
      }
    }
  }

  void _warmDown(PointerDownEvent event) {
    if (_disposed || !mounted || !_motionEnabled || _pressedPointer != null) {
      return;
    }
    _pressedPointer = event.pointer;
    _pressOrigin = event.position;
    _warm.forward(from: 0);
  }

  void _warmUp(PointerEvent event) {
    if (_disposed || !mounted || _pressedPointer != event.pointer) return;
    _pressedPointer = null;
    _pressOrigin = null;
    _warm.animateBack(0, duration: AppDurations.micro, curve: AppCurves.smooth);
  }

  void _warmMove(PointerMoveEvent event) {
    if (_disposed || !mounted) return;
    if (_pressedPointer == event.pointer &&
        _pressOrigin != null &&
        (event.position - _pressOrigin!).distance > kTouchSlop) {
      _warmUp(event);
    }
  }

  @override
  void dispose() {
    // LongPressDraggable swaps this child for its feedback after the pointer's
    // hit-test route has been recorded. That old route can still deliver move,
    // up or cancel events to this Listener after its controllers are disposed.
    _disposed = true;
    _pressedPointer = null;
    _pressOrigin = null;
    _exit.dispose();
    _warm.dispose();
    super.dispose();
  }

  /// 先播离场、后落库。
  ///
  /// 反过来的话 tilesProvider 会立刻推回新列表、磁贴直接从树上消失，
  /// 离场动画根本没有机会播。
  Future<void> _remove() async {
    // 防重入。✕ 在 Stack 里是 card 的兄弟，连点两次不能触发二次落库。
    if (_removing || _exit.isAnimating || _exit.isCompleted) return;
    final Future<bool> Function()? onRemove = widget.onRemove;
    if (onRemove == null) return;
    final (String, String) identity = (widget.tile.catId, widget.tile.id);
    setState(() => _removing = true);
    if (_motionEnabled) {
      try {
        await _exit.forward().orCancel;
      } on TickerCanceled {
        if (!mounted || identity != (widget.tile.catId, widget.tile.id)) return;
        if (_motionEnabled) {
          setState(() {
            _exit.value = 0;
            _removing = false;
          });
          return;
        }
        _exit.value = 1;
      }
    } else {
      _exit.value = 1;
    }
    if (!mounted || identity != (widget.tile.catId, widget.tile.id)) return;

    // 落库失败就把磁贴还原成可见。丢掉这一步的话：动画已经缩到 0、格子还
    // 被占着，而上面那道 _exit.isCompleted 守卫又挡住重试——用户面对的是
    // 一块看不见却占位的幽灵磁贴，且零提示。
    final bool saved = await onRemove();
    if (!mounted || identity != (widget.tile.catId, widget.tile.id) || saved) {
      return;
    }
    if (!_motionEnabled) {
      setState(() {
        _exit.value = 0;
        _removing = false;
      });
      return;
    }
    try {
      await _exit.reverse().orCancel;
    } on TickerCanceled {
      if (mounted && identity == (widget.tile.catId, widget.tile.id)) {
        _exit.value = 0;
      }
    }
    if (mounted && identity == (widget.tile.catId, widget.tile.id)) {
      setState(() => _removing = false);
    }
  }

  void _open(RecordType type) {
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    widget.onOpenRecord!(
      catId: widget.tile.catId,
      type: type,
      sourceRect: box.localToGlobal(Offset.zero) & box.size,
    );
  }

  @override
  Widget build(BuildContext context) {
    final RecordType? type = RecordType.fromStorageKey(widget.tile.recordType);

    // 数据库里存着本版本不认识的类型：静默跳过而不是崩掉整个首页。
    if (type == null) return const SizedBox.shrink();

    final TileDisplayData? displayData = widget.displayData;
    TileState? state = displayData?.state;
    List<WeightTrendPoint> weightTrend =
        displayData?.weightTrend ?? const <WeightTrendPoint>[];
    Object? error;
    Object? trendError;
    if (displayData == null) {
      final TileKey key = (catId: widget.tile.catId, type: type);
      state = ref.watch(tileStateProvider(key));
      error =
          ref.watch(tileRecordsProvider(key)).error ??
          ref.watch(tileRuleProvider(key)).error;
      if (type == RecordType.weight) {
        final AsyncValue<List<CatRecord>> history = ref.watch(
          tileWeightTrendRecordsProvider(widget.tile.catId),
        );
        trendError = history.error;
        if (history.hasValue) {
          weightTrend = weightTrendPoints(history.requireValue);
        }
      }
    }

    // 编辑态里单击什么也不做，双击才换尺寸。正因如此，tap 与 doubleTap 共存
    // 带来的那 300ms 单击延迟不可感知；非编辑态不挂双击，开弹窗依旧即时。
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);
    Widget card = CreamCard(
      border: Border.all(color: widget.accent.withValues(alpha: 0.34)),
      onTap: widget.editing || widget.onOpenRecord == null
          ? null
          : () => _open(type),
      onDoubleTap: widget.editing ? widget.onToggleSize : null,
      child: MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(disableAnimations: !_motionEnabled),
        child: TileContent(
          type: type,
          state: state,
          accent: widget.accent,
          isWide: widget.tile.size == TileSize.wide,
          weightTrend: weightTrend,
          error: error,
          trendError: trendError,
          reserveHistorySpace: !widget.editing && widget.onOpenHistory != null,
        ),
      ),
    );
    card = _OverdueTileGlow(
      active: error == null && state is TileCountdown && state.isOverdue,
      motionEnabled: _motionEnabled,
      color: palette.overdue,
      child: card,
    );

    // A raw pointer listener adds visual anticipation without competing with
    // the grid's long-press drag recognizer or vertical scrolling.
    card = Listener(
      key: _cardBodyKey,
      onPointerDown: _warmDown,
      onPointerMove: _warmMove,
      onPointerUp: _warmUp,
      onPointerCancel: _warmUp,
      child: AnimatedBuilder(
        animation: _warm,
        builder: (BuildContext context, Widget? child) => Transform.translate(
          key: const ValueKey<String>('tile-hold-warmup'),
          offset: Offset(0, 1.8 * AppCurves.smooth.transform(_warm.value)),
          child: child,
        ),
        child: card,
      ),
    );

    if (widget.editing && _motionEnabled) {
      // RepaintBoundary 隔离循环动画，不牵连父级重绘——性能预算的硬要求。
      card = RepaintBoundary(
        key: kJiggleKey,
        child: AnimatedBuilder(
          animation: widget.jiggle,
          builder: (BuildContext context, Widget? child) => Transform.rotate(
            angle:
                _kJiggleRadians *
                math.sin(2 * math.pi * (widget.jiggle.value + _jigglePhase)),
            child: child,
          ),
          child: card,
        ),
      );
    }

    card = AnimatedBuilder(
      animation: _exit,
      builder: (BuildContext context, Widget? child) {
        if (_exit.value == 0) return child!;
        // 关了动效的人不该看见旋转飞走，只淡出。
        if (!_motionEnabled) {
          return Opacity(opacity: 1 - _exit.value, child: child);
        }
        return Transform.rotate(
          angle: 0.4 * _exit.value,
          child: Transform.scale(scale: 1 - _exit.value, child: child),
        );
      },
      child: card,
    );

    return Stack(
      clipBehavior: Clip.none, // ✕ 探到磁贴外面，别被裁掉
      children: <Widget>[
        Positioned.fill(child: card),
        if (!widget.editing && widget.onOpenHistory != null)
          Positioned(
            top: 0,
            right: 0,
            child: Semantics(
              label: '查看${type.label}历史',
              button: true,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () =>
                    widget.onOpenHistory!(catId: widget.tile.catId, type: type),
                child: SizedBox.square(
                  dimension: 44,
                  child: Center(
                    child: Icon(
                      Icons.history,
                      size: 18,
                      color: CreamPalette.of(
                        Theme.of(context).brightness,
                      ).textTertiary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (widget.editing && !_removing)
          Positioned(
            top: -6,
            right: -6,
            child: _RemoveButton(onTap: _remove, reduceMotion: !_motionEnabled),
          ),
      ],
    );
  }
}

/// Only the shadow layer repaints on a breath; the card remains a cached child.
class _OverdueTileGlow extends StatefulWidget {
  const _OverdueTileGlow({
    required this.active,
    required this.motionEnabled,
    required this.color,
    required this.child,
  });

  final bool active;
  final bool motionEnabled;
  final Color color;
  final Widget child;

  @override
  State<_OverdueTileGlow> createState() => _OverdueTileGlowState();
}

class _OverdueTileGlowState extends State<_OverdueTileGlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: AppDurations.breath,
  );

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _OverdueTileGlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.active && widget.motionEnabled) {
      if (!_breath.isAnimating) _breath.repeat();
    } else {
      _breath.stop();
      if (!widget.active) _breath.value = 0;
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    clipBehavior: Clip.none,
    children: [
      Positioned.fill(
        child: IgnorePointer(
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _breath,
              builder: (context, _) {
                final amount = (1 - math.cos(_breath.value * 2 * math.pi)) / 2;
                return DecoratedBox(
                  key: const ValueKey<String>('tile-overdue-glow'),
                  decoration: BoxDecoration(
                    borderRadius: AppShapes.tile,
                    boxShadow: [
                      if (widget.active)
                        BoxShadow(
                          color: widget.color.withValues(
                            alpha: 0.10 + amount * 0.10,
                          ),
                          blurRadius: 16 + amount * 6,
                          spreadRadius: 0.5 + amount,
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
      widget.child,
    ],
  );
}

/// 编辑态右上角的移除按钮。进场是 scale 0→1 的弹簧。
class _RemoveButton extends StatefulWidget {
  const _RemoveButton({required this.onTap, required this.reduceMotion});

  final VoidCallback onTap;
  final bool reduceMotion;

  @override
  State<_RemoveButton> createState() => _RemoveButtonState();
}

class _RemoveButtonState extends State<_RemoveButton>
    with SingleTickerProviderStateMixin {
  /// unbounded 让弹簧可以越过 1.0 轻微过冲。
  late final AnimationController _in = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  @override
  void initState() {
    super.initState();
    if (widget.reduceMotion) {
      _in.value = 1;
    } else {
      _in.animateWith(SpringSimulation(AppCurves.spring, 0, 1, 0));
    }
  }

  @override
  void didUpdateWidget(covariant _RemoveButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reduceMotion) _in.value = 1;
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _in,
      builder: (BuildContext context, Widget? child) => Transform.scale(
        // clamp 上界防弹簧过冲过头；下界写 0.0 而非 0 是为了让静态类型是 double。
        // 不加 transformHitTests: false——弹进来的头几帧 scale 接近 0、按钮点不到，
        // 这正是想要的：删除是不可逆操作，不该在还看不见的时候就能被误触。
        scale: _in.value.clamp(0.0, 1.1),
        child: child,
      ),
      child: Semantics(
        label: '移除磁贴',
        button: true,
        child: GestureDetector(
          onTap: widget.onTap,
          // 命中区撑到 32×32，且只朝磁贴内侧展开（圆圈仍贴在盒子右上角，
          // 视觉位置和直径都不变）。圆圈只有 22px 且有 6px 探到磁贴外面，
          // 而 RenderBox.hitTest 先做 size.contains——探出去的部分点不到，
          // 真正可点的只剩图标那十来个像素，远低于 WCAG 2.2 的 24×24 最小
          // 目标尺寸，而删除是不可逆操作。撑到 32 后落在磁贴内的有效区是
          // 26×26。
          //
          // opaque 是必需的：默认的 deferToChild 只在圆圈本身被命中时才算
          // 命中，撑大盒子等于没撑。
          behavior: HitTestBehavior.opaque,
          child: SizedBox.square(
            dimension: 32,
            child: Align(
              alignment: Alignment.topRight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  shape: BoxShape.circle,
                  boxShadow: AppShapes.pressed(
                    CreamPalette.of(Theme.of(context).brightness),
                  ),
                ),
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.close, size: 14),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/motion.dart';
import '../../core/theme/shapes.dart';
import '../../core/widgets/paw_toast.dart';
import '../../data/db/database.dart';
import '../../data/models/record_type.dart';
import '../../data/providers.dart';
import '../home/tile_edit_mode.dart';
import '../home/drawer_motion.dart';
import '../home/tile_motion.dart';

/// 外部触发首页分类抽屉展开/收起的轻量控制器。
class CategoryDrawerController {
  VoidCallback? _onOpen;
  VoidCallback? _onClose;
  VoidCallback? _onToggle;

  void _attach({
    required VoidCallback onOpen,
    required VoidCallback onClose,
    required VoidCallback onToggle,
  }) {
    _onOpen = onOpen;
    _onClose = onClose;
    _onToggle = onToggle;
  }

  void _detach(VoidCallback onOpen) {
    if (identical(_onOpen, onOpen)) {
      _onOpen = null;
      _onClose = null;
      _onToggle = null;
    }
  }

  void open() => _onOpen?.call();
  void close() => _onClose?.call();
  void toggle() => _onToggle?.call();
}

/// 首页底部的分类抽屉。
///
/// 抽屉不是一条新路由，而是首页 Stack 中的悬浮层。它保留三档高度，
/// 行本体打开统一记录弹窗，右侧按钮只负责把类型加入或移出首页磁贴。
class CategoryDrawer extends ConsumerStatefulWidget {
  const CategoryDrawer({
    required this.catId,
    required this.onOpenRecord,
    this.onOpenHistory,
    this.showCollapsedHandle = true,
    this.controller,
    super.key,
  });

  final String catId;
  final ValueChanged<RecordType> onOpenRecord;
  final ValueChanged<RecordType>? onOpenHistory;

  /// 为 `false` 时收起态完全隐藏不占用底部区域，由页面内自定义按钮经 [controller] 展开。
  final bool showCollapsedHandle;

  final CategoryDrawerController? controller;

  @override
  ConsumerState<CategoryDrawer> createState() => _CategoryDrawerState();
}

class _CategoryDrawerState extends ConsumerState<CategoryDrawer>
    with SingleTickerProviderStateMixin {
  static const double _minHandleHeight = 64;
  static const double _expandedHeaderHeight = 80;

  double _handleHeight = _minHandleHeight;
  late double _height = widget.showCollapsedHandle ? _minHandleHeight : 0;
  double _availableHeight = 0;
  double? _snapTarget;
  bool _reduceMotion = false;
  late final AnimationController _snap;
  late final DrawerMotionController _motion;
  late final TileFlightCoordinator _flights;
  final Set<RecordType> _pending = <RecordType>{};
  PawToastHandle? _toast;

  double get _collapsedHeight => widget.showCollapsedHandle ? _handleHeight : 0;

  @override
  void initState() {
    super.initState();
    _motion = ref.read(drawerMotionProvider);
    _flights = ref.read(tileFlightProvider);
    _snap = AnimationController.unbounded(vsync: this, value: _height)
      ..addListener(_onSnapTick);
    widget.controller?._attach(
      onOpen: _open,
      onClose: _close,
      onToggle: _toggle,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    final double previousCollapsed = _collapsedHeight;
    final double scaledLabelHeight =
        MediaQuery.textScalerOf(context).scale(14) * 1.5;
    _handleHeight = math.max(_minHandleHeight, 24 + scaledLabelHeight);
    final double nextCollapsed = _collapsedHeight;
    if (_height <= previousCollapsed + 1 || _height < nextCollapsed) {
      _height = nextCollapsed;
    }
    if ((_reduceMotion || !TickerMode.valuesOf(context).enabled) &&
        _snap.isAnimating) {
      _snap.stop();
      _height = _snapTarget ?? _height;
      scheduleMicrotask(() {
        if (mounted) _publishProgress();
      });
    }
  }

  @override
  void didUpdateWidget(covariant CategoryDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller?._detach(_open);
      widget.controller?._attach(
        onOpen: _open,
        onClose: _close,
        onToggle: _toggle,
      );
    }
    if (oldWidget.showCollapsedHandle != widget.showCollapsedHandle) {
      final double oldCollapsed = oldWidget.showCollapsedHandle
          ? _handleHeight
          : 0;
      if (_height <= oldCollapsed + 1) {
        _snap.stop();
        _height = _collapsedHeight;
        scheduleMicrotask(() {
          if (mounted) _publishProgress();
        });
      }
    }
    if (oldWidget.catId == widget.catId) return;
    _snap.stop();
    _height = _collapsedHeight;
    _pending.clear();
    _toast?.close();
    scheduleMicrotask(() {
      _flights.cancelCat(oldWidget.catId);
      if (mounted) _motion.update(this, 0);
    });
  }

  @override
  void dispose() {
    widget.controller?._detach(_open);
    _toast?.close();
    final catId = widget.catId;
    scheduleMicrotask(() {
      _motion.release(this);
      _flights.cancelCat(catId);
    });
    _snap.dispose();
    super.dispose();
  }

  void _onSnapTick() => _setHeight(_snap.value);

  double get _halfHeight => _availableHeight <= 0
      ? 360
      : math.min(_availableHeight, _availableHeight * 0.52);

  void _setHeight(double value) {
    final double min = _collapsedHeight;
    final double max = _availableHeight <= 0
        ? math.max(min, value)
        : math.max(min, _availableHeight);
    setState(() => _height = value.clamp(min, max));
    _publishProgress();
  }

  void _publishProgress() {
    final double distance = math.max(1, _halfHeight - _collapsedHeight);
    _motion.update(this, (_height - _collapsedHeight) / distance);
  }

  Future<void> _toggleType(RecordType type, bool active) async {
    if (_pending.contains(type)) return;
    final catId = widget.catId;
    final key = (catId: catId, type: type);
    final source = _flights.rectFor(
      catId,
      type,
      active ? TileMotionRole.tile : TileMotionRole.drawerRow,
    );
    final ticket = !active && _flights.hasGrid(catId)
        ? _flights.prepareArrival(key)
        : null;
    setState(() => _pending.add(type));
    bool committed = false;
    try {
      final repository = ref.read(tileRepositoryProvider);
      if (active) {
        await repository.remove(catId, type);
      } else {
        final added = await repository.add(catId, type);
        if (!added) {
          if (ticket != null) _flights.cancelArrival(ticket);
          return;
        }
      }
      committed = true;
      if (!mounted || widget.catId != catId) {
        if (ticket != null) _flights.cancelArrival(ticket);
        return;
      }
      if (active) {
        await _flights.flyToDrawer(context: context, key: key, source: source);
      } else if (ticket != null) {
        _animateTo(_collapsedHeight);
        await _flights.flyToTile(
          context: context,
          ticket: ticket,
          source: source,
        );
      }
    } catch (_) {
      if (ticket != null) _flights.cancelArrival(ticket);
      if (!committed && mounted && widget.catId == catId) {
        _toast = showPawToast(context, active ? '移除没保存成功' : '添加没保存成功');
      }
    } finally {
      if (mounted && widget.catId == catId) {
        setState(() => _pending.remove(type));
      }
    }
  }

  void _open() {
    if (!mounted) return;
    _animateTo(_halfHeight);
  }

  void _close() {
    if (!mounted) return;
    _animateTo(_collapsedHeight);
  }

  void _toggle() {
    _animateTo(_height <= _collapsedHeight + 1 ? _halfHeight : _collapsedHeight);
  }

  void _animateTo(double target, {double velocity = 0}) {
    final double min = _collapsedHeight;
    final double clamped = target.clamp(min, math.max(min, _availableHeight));
    _snapTarget = clamped;
    _snap.stop();
    if (_reduceMotion) {
      _setHeight(clamped);
      return;
    }
    final double distance = (clamped - _height).abs();
    if (distance < 0.5) {
      _setHeight(clamped);
      return;
    }
    final double refDistance = math.max(1, _halfHeight - min);
    final double ratio = (distance / refDistance).clamp(0.0, 1.4);
    final bool isFling = velocity.abs() >= 400;
    final Duration duration = isFling
        ? Duration(
            milliseconds: (360 - (velocity.abs() / 30).clamp(0, 100)).round(),
          )
        : Duration(milliseconds: (320 + 120 * ratio).round());
    final Curve curve = isFling ? AppCurves.sheet : AppCurves.drawer;
    _snap.value = _height;
    _snap.animateTo(clamped, duration: duration, curve: curve);
  }

  void _onDragUpdate(DragUpdateDetails details) {
    _snap.stop();
    _snapTarget = null;
    _setHeight(_height - details.delta.dy);
  }

  void _onDragEnd(DragEndDetails details) {
    final double velocity = -(details.primaryVelocity ?? 0);
    final List<double> snaps = <double>[
      _collapsedHeight,
      _halfHeight,
      _availableHeight,
    ];
    final double target;
    if (velocity > 500) {
      target = snaps.firstWhere(
        (double value) => value > _height + 1,
        orElse: () => snaps.last,
      );
    } else if (velocity < -500) {
      target = snaps.lastWhere(
        (double value) => value < _height - 1,
        orElse: () => snaps.first,
      );
    } else {
      target = snaps.reduce(
        (double a, double b) =>
            (a - _height).abs() <= (b - _height).abs() ? a : b,
      );
    }
    _animateTo(target, velocity: velocity);
  }

  @override
  Widget build(BuildContext context) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);
    final bool editing = ref.watch(tileEditModeProvider);
    ref.listen<bool>(tileEditModeProvider, (_, next) {
      if (!next) return;
      _snap.stop();
      _height = _collapsedHeight;
      _motion.update(this, 0);
    });

    // 编辑态里唯一该动的是磁贴，抽屉退场。
    //
    // 淡出的同时必须 IgnorePointer：把手那一格是 HitTestBehavior.opaque 的
    // GestureDetector，只把透明度降到 0 它照样吃点击——一个看不见的东西
    // 拦下「点空白处退出编辑态」，是最难查的那类 bug。
    //
    // curve 必须显式写：ImplicitlyAnimatedWidget 默认 Curves.linear，
    // 不写就破了「全 App 只用 AppCurves 四条曲线」这条纪律。
    return IgnorePointer(
      ignoring: editing,
      child: AnimatedOpacity(
        opacity: editing ? 0 : 1,
        duration: _reduceMotion ? Duration.zero : AppDurations.normal,
        curve: AppCurves.emphasized,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final previousAvailableHeight = _availableHeight;
            _availableHeight = constraints.maxHeight;
            if (_availableHeight > 0 && _height > _availableHeight) {
              _height = _availableHeight;
            }
            if (previousAvailableHeight != _availableHeight) {
              scheduleMicrotask(() {
                if (mounted) _publishProgress();
              });
            }

            final bool expanded = _height > _collapsedHeight + 1;
            final double panelHeight = _height.clamp(
              _collapsedHeight,
              math.max(_collapsedHeight, constraints.maxHeight),
            );
            final bool showPanel =
                widget.showCollapsedHandle || panelHeight > 0.5;
            if (!showPanel) {
              return const SizedBox.shrink();
            }
            final TextStyle? headerStyle = Theme.of(
              context,
            ).textTheme.titleMedium;
            final double headerLineHeight =
                MediaQuery.textScalerOf(context).scale(
                  headerStyle?.fontSize ?? 16,
                ) *
                (headerStyle?.height ?? 1.5);
            // Include the handle and its vertical padding. At large text scales
            // the title can be taller than the compact 80 px threshold.
            final double expandedHeaderHeight = math.max(
              _expandedHeaderHeight,
              28 + math.max(kMinInteractiveDimension, headerLineHeight),
            );
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                if (expanded)
                  GestureDetector(
                    key: const ValueKey<String>('category-drawer-backdrop'),
                    onTap: () => _animateTo(_collapsedHeight),
                    behavior: HitTestBehavior.opaque,
                    child: const SizedBox.expand(),
                  ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: SizedBox(
                    key: const ValueKey<String>('category-drawer-panel'),
                    height: panelHeight,
                    width: constraints.maxWidth,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragUpdate: _onDragUpdate,
                      onVerticalDragEnd: _onDragEnd,
                      child: Material(
                        color: palette.surface,
                        elevation: expanded ? 10 : 4,
                        borderRadius: AppShapes.sheet,
                        clipBehavior: Clip.antiAlias,
                        // The expanded toolbar needs 76 px. During the first
                        // spring frames retain a compact preview to avoid overflow.
                        child: panelHeight >= expandedHeaderHeight
                            ? _ExpandedDrawer(
                                catId: widget.catId,
                                onOpenRecord: widget.onOpenRecord,
                                onOpenHistory: widget.onOpenHistory,
                                palette: palette,
                                onCollapse: () => _animateTo(_collapsedHeight),
                                pending: _pending,
                                onToggle: _toggleType,
                                onExpand: () => _animateTo(_availableHeight),
                                onDragUpdate: _onDragUpdate,
                                onDragEnd: _onDragEnd,
                              )
                            : widget.showCollapsedHandle
                            ? TileMotionAnchor(
                                catId: widget.catId,
                                role: TileMotionRole.drawerHandle,
                                child: _CollapsedHandle(onTap: _toggle),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CollapsedHandle extends StatelessWidget {
  const _CollapsedHandle({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '打开分类',
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Theme.of(context).dividerColor,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            const SizedBox(height: 9),
            const Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.category_outlined, size: 18),
                SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '添加记录',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ExpandedDrawer extends ConsumerWidget {
  const _ExpandedDrawer({
    required this.catId,
    required this.onOpenRecord,
    required this.onOpenHistory,
    required this.palette,
    required this.onCollapse,
    required this.onExpand,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.pending,
    required this.onToggle,
  });

  final String catId;
  final ValueChanged<RecordType> onOpenRecord;
  final ValueChanged<RecordType>? onOpenHistory;
  final CreamPalette palette;
  final VoidCallback onCollapse;
  final VoidCallback onExpand;
  final ValueChanged<DragUpdateDetails> onDragUpdate;
  final ValueChanged<DragEndDetails> onDragEnd;
  final Set<RecordType> pending;
  final void Function(RecordType type, bool active) onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Tile>> tiles = ref.watch(tilesProvider(catId));
    final Set<RecordType> active = <RecordType>{};
    if (tiles.hasValue) {
      for (final Tile tile in tiles.requireValue) {
        final RecordType? type = RecordType.fromStorageKey(tile.recordType);
        if (type != null) active.add(type);
      }
    }
    var entranceIndex = 0;

    return Column(
      children: <Widget>[
        TileMotionAnchor(
          catId: catId,
          role: TileMotionRole.drawerHandle,
          child: GestureDetector(
            key: const ValueKey<String>('category-drawer-drag-handle'),
            behavior: HitTestBehavior.opaque,
            onTap: onExpand,
            onVerticalDragUpdate: onDragUpdate,
            onVerticalDragEnd: onDragEnd,
            child: Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 6),
              child: Column(
                children: <Widget>[
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.divider,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      const SizedBox(width: 20),
                      Text(
                        '添加记录',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: '收起分类',
                        onPressed: onCollapse,
                        icon: const Icon(Icons.keyboard_arrow_down),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
            child: Column(
              children: <Widget>[
                for (final RecordCategory category
                    in RecordCategory.values) ...<Widget>[
                  _entrance(
                    context,
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
                      child: Text(
                        category.label,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    entranceIndex++,
                  ),
                  for (final RecordType type
                      in RecordType.grouped[category] ?? const <RecordType>[])
                    _entrance(
                      context,
                      _RecordTypeRow(
                        key: ValueKey<String>('drawer-row-${type.name}'),
                        catId: catId,
                        type: type,
                        active: active.contains(type),
                        onOpen: () => onOpenRecord(type),
                        onOpenHistory: onOpenHistory == null
                            ? null
                            : () => onOpenHistory!(type),
                        pending: pending.contains(type) || !tiles.hasValue,
                        onToggle: () => onToggle(type, active.contains(type)),
                      ),
                      entranceIndex++,
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _entrance(BuildContext context, Widget child, int index) {
    if (MediaQuery.disableAnimationsOf(context)) return child;

    final delay = Duration(milliseconds: 28 * math.min(index, 8));
    final duration = delay + AppDurations.normal;
    // Keep the stagger on the animation timeline. A delayed Future outlives a
    // dismissed drawer; this native controller is cancelled when disposed.
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: duration,
      curve: Interval(
        delay.inMicroseconds / duration.inMicroseconds,
        1,
        curve: AppCurves.smooth,
      ),
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - value)),
          child: child,
        ),
      ),
    );
  }
}

class _RecordTypeRow extends StatelessWidget {
  const _RecordTypeRow({
    required this.catId,
    required this.type,
    required this.active,
    required this.onOpen,
    required this.onOpenHistory,
    required this.onToggle,
    required this.pending,
    super.key,
  });

  final String catId;
  final RecordType type;
  final bool active;
  final VoidCallback onOpen;
  final VoidCallback? onOpenHistory;
  final VoidCallback onToggle;
  final bool pending;

  @override
  Widget build(BuildContext context) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);
    return ListTile(
      key: key,
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      onTap: onOpen,
      leading: TileMotionAnchor(
        catId: catId,
        type: type,
        role: TileMotionRole.drawerRow,
        child: Icon(type.icon, size: 21),
      ),
      title: Text(type.label),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (onOpenHistory != null)
            IconButton(
              key: ValueKey<String>('drawer-history-${type.name}'),
              tooltip: '查看${type.label}历史',
              onPressed: onOpenHistory,
              icon: Icon(
                Icons.history,
                size: 19,
                color: palette.textTertiary,
              ),
            ),
          IconButton(
            tooltip: active ? '移除${type.label}' : '添加${type.label}',
            onPressed: pending ? null : onToggle,
            icon: Icon(active ? Icons.remove : Icons.add),
          ),
        ],
      ),
    );
  }
}

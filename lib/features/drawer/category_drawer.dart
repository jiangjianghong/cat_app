import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/motion.dart';
import '../../core/theme/shapes.dart';
import '../../data/db/database.dart';
import '../../data/models/enums.dart';
import '../../data/models/record_type.dart';
import '../../data/providers.dart';
import '../../data/repositories/tile_repository.dart';
import '../home/tile_edit_mode.dart';

/// 首页底部的分类抽屉。
///
/// 抽屉不是一条新路由，而是首页 Stack 中的悬浮层。它保留三档高度，
/// 行本体打开统一记录弹窗，右侧按钮只负责把类型加入或移出首页磁贴。
class CategoryDrawer extends ConsumerStatefulWidget {
  const CategoryDrawer({
    required this.catId,
    required this.onOpenRecord,
    super.key,
  });

  final String catId;
  final ValueChanged<RecordType> onOpenRecord;

  @override
  ConsumerState<CategoryDrawer> createState() => _CategoryDrawerState();
}

class _CategoryDrawerState extends ConsumerState<CategoryDrawer> {
  static const double _handleHeight = 64;

  double _height = _handleHeight;
  double _availableHeight = 0;

  double get _halfHeight => _availableHeight <= 0
      ? 360
      : math.min(_availableHeight, _availableHeight * 0.52);

  void _setHeight(double value) {
    final double max = _availableHeight <= 0 ? value : _availableHeight;
    setState(() => _height = value.clamp(_handleHeight, max));
  }

  void _toggle() {
    _animateTo(_height <= _handleHeight + 1 ? _halfHeight : _handleHeight);
  }

  void _animateTo(double target, {double velocity = 0}) {
    final double clamped = target.clamp(
      _handleHeight,
      math.max(_handleHeight, _availableHeight),
    );
    setState(() => _height = clamped);
  }

  void _onDragUpdate(DragUpdateDetails details) {
    _setHeight(_height - details.delta.dy);
  }

  void _onDragEnd(DragEndDetails details) {
    final double velocity = -(details.primaryVelocity ?? 0);
    final List<double> snaps = <double>[
      _handleHeight,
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
        duration: AppDurations.normal,
        curve: AppCurves.emphasized,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            _availableHeight = constraints.maxHeight;
            if (_availableHeight > 0 && _height > _availableHeight) {
              _height = _availableHeight;
            }

            final bool expanded = _height > _handleHeight + 1;
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                if (expanded)
                  GestureDetector(
                    key: const ValueKey<String>('category-drawer-backdrop'),
                    onTap: () => _animateTo(_handleHeight),
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.10),
                    ),
                  ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: SizedBox(
                    key: const ValueKey<String>('category-drawer-panel'),
                    height: _height.clamp(
                      _handleHeight,
                      math.max(_handleHeight, constraints.maxHeight),
                    ),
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
                        child: expanded
                            ? _ExpandedDrawer(
                                catId: widget.catId,
                                onOpenRecord: widget.onOpenRecord,
                                palette: palette,
                                onCollapse: () => _animateTo(_handleHeight),
                                onExpand: () => _animateTo(_availableHeight),
                                onDragUpdate: _onDragUpdate,
                                onDragEnd: _onDragEnd,
                              )
                            : _CollapsedHandle(onTap: _toggle),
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
                Text('添加记录'),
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
    required this.palette,
    required this.onCollapse,
    required this.onExpand,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final String catId;
  final ValueChanged<RecordType> onOpenRecord;
  final CreamPalette palette;
  final VoidCallback onCollapse;
  final VoidCallback onExpand;
  final ValueChanged<DragUpdateDetails> onDragUpdate;
  final ValueChanged<DragEndDetails> onDragEnd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Tile>> tiles = ref.watch(tilesProvider(catId));
    final Set<RecordType> active = <RecordType>{};
    int usedSlots = 0;
    if (tiles.hasValue) {
      for (final Tile tile in tiles.requireValue) {
        final RecordType? type = RecordType.fromStorageKey(tile.recordType);
        if (type != null) active.add(type);
        usedSlots += tile.size.slots;
      }
    }

    return Column(
      children: <Widget>[
        GestureDetector(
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
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
            child: Column(
              children: <Widget>[
                for (final RecordCategory category
                    in RecordCategory.values) ...<Widget>[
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
                  for (final RecordType type
                      in RecordType.grouped[category] ?? const <RecordType>[])
                    _RecordTypeRow(
                      key: ValueKey<String>('drawer-row-${type.name}'),
                      type: type,
                      active: active.contains(type),
                      canAdd:
                          active.contains(type) ||
                          usedSlots + 1 <= TileRepository.maxSlots,
                      onOpen: () => onOpenRecord(type),
                      onToggle: () async {
                        final TileRepository repository = ref.read(
                          tileRepositoryProvider,
                        );
                        if (active.contains(type)) {
                          await repository.remove(catId, type);
                        } else if (usedSlots + 1 <= TileRepository.maxSlots) {
                          await repository.add(catId, type);
                        }
                      },
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _RecordTypeRow extends StatelessWidget {
  const _RecordTypeRow({
    required this.type,
    required this.active,
    required this.canAdd,
    required this.onOpen,
    required this.onToggle,
    super.key,
  });

  final RecordType type;
  final bool active;
  final bool canAdd;
  final VoidCallback onOpen;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final bool disabled = !active && !canAdd;
    return ListTile(
      key: key,
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      onTap: onOpen,
      leading: Icon(type.icon, size: 21),
      title: Text(type.label),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (disabled)
            const Padding(
              padding: EdgeInsets.only(right: 6),
              child: Text('先移除一个', style: TextStyle(fontSize: 11)),
            ),
          IconButton(
            tooltip: active ? '移除${type.label}' : '添加${type.label}',
            onPressed: disabled ? null : onToggle,
            icon: Icon(active ? Icons.remove : Icons.add),
          ),
        ],
      ),
    );
  }
}

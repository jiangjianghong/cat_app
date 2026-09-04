import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/motion.dart';
import '../../../core/theme/shapes.dart';
import '../../../core/utils/haptics.dart';
import '../../../data/db/database.dart';
import '../../../data/models/enums.dart';
import '../../../data/models/record_type.dart';
import '../../../data/providers.dart';
import '../tile_edit_mode.dart';
import 'slot_transition.dart';
import 'tile_card.dart';
import 'tile_layout.dart';

/// 首页磁贴网格。2 列，wide 占满一行、small 占半行。
///
/// 用 Stack + [SlotTransition] 而不是 Wrap：布局由 [layoutTiles] 这个纯函数
/// 算出每块的 Rect，让位、落位、换尺寸重排全都成为 Rect 变化的副产品。
class TileGrid extends ConsumerStatefulWidget {
  const TileGrid({
    required this.catId,
    required this.accent,
    this.onOpenRecord,
    super.key,
  });

  final String catId;
  final Color accent;
  final TileRecordOpener? onOpenRecord;

  @override
  ConsumerState<TileGrid> createState() => _TileGridState();
}

class _TileGridState extends ConsumerState<TileGrid>
    with SingleTickerProviderStateMixin {
  /// 单个 controller 驱动全部磁贴的抖动，不是每块一个。
  late final AnimationController _jiggle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  /// 工作顺序。已过滤未知类型，与 layout.slots 共用同一套下标。
  List<Tile> _order = const <Tile>[];

  int? _dragIndex;

  /// 松手落位的起点，以及它属于哪一块——用 id 而不是下标记住：落位这一帧
  /// _dragIndex 已经清空，拿下标比对永远不会命中。
  String? _dropId;
  Rect? _dropFrom;

  final Set<String> _removing = <String>{};

  @override
  void dispose() {
    _jiggle.dispose();
    super.dispose();
  }

  /// 拖拽中或有磁贴正在播离场动画时，忽略来自 stream 的列表。
  ///
  /// 否则拖到一半列表被重置、手上的磁贴会跳。落库后 stream 推回的顺序
  /// 与 _order 一致，自然收敛。
  void _sync(List<Tile> fromDb) {
    if (_dragIndex != null || _removing.isNotEmpty) return;
    // 必须可增删：拖拽换位靠 insert/removeAt 就地改这个列表。
    final List<Tile> next = knownTiles(fromDb).toList();
    if (_sameLayoutInput(next, _order)) return;
    _order = next;
  }

  /// 布局输入变没变。比 id 也比 size——`layoutTiles` 两个都吃，只比顺序会
  /// 漏掉「尺寸改了、顺序没动」这一类变化。
  static bool _sameLayoutInput(List<Tile> a, List<Tile> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id || a[i].size != b[i].size) return false;
    }
    return true;
  }

  void _onDragStarted(int index) {
    ref.read(tileEditModeProvider.notifier).enter();
    ref.read(hapticsProvider).selectionClick();
    setState(() {
      _dragIndex = index;
      _dropId = null;
      _dropFrom = null;
    });
  }

  void _onDragUpdate(DragUpdateDetails details, double width) {
    final int? from = _dragIndex;
    if (from == null) return;

    final RenderBox? box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;

    // 判断用的布局必须**排除被拖的那一块**，否则会抽动：它换到新下标后会
    // 改变贪心换行的结果、把自己的中心挪离指针，于是「换回去」反而更近，
    // 指针不动顺序也会每帧来回翻。排除自己之后其余磁贴的相对顺序在一次拖拽
    // 里恒定，目标下标就只取决于指针，一轮到不动点。
    final List<Tile> others = _order.toList()..removeAt(from);

    // 必须转成局部坐标：insertionIndexFor 比的是 layoutTiles 算出的 rect，
    // 那是以网格左上角为原点的。喂全局坐标进去下标会恒为 0。
    final int to = insertionIndexFor(
      layout: layoutTiles(tiles: others, width: width),
      localPosition: box.globalToLocal(details.globalPosition),
    );
    if (to == from) return;

    setState(() {
      _order.insert(to, _order.removeAt(from));
      _dragIndex = to;
    });
    ref.read(hapticsProvider).selectionClick();
  }

  /// 落位并落库。[globalTopLeft] 是 feedback 松手时的全局左上角。
  ///
  /// 挂在 `onDraggableCanceled` 而不是 `onDragEnd` 上，所以这里要自己判
  /// mounted——前者不带 Flutter 的 mounted 守卫，理由见调用点。
  Future<void> _onDragEnd(Offset globalTopLeft, Size size) async {
    if (!mounted) return;

    final int? from = _dragIndex;
    final List<String> ids = _order.map((Tile t) => t.id).toList();

    setState(() {
      _dragIndex = null;
      // 从手指离开的位置弹回格子，避免 feedback 原地消失、真磁贴在别处
      // 闪现的接缝。
      _dropId = from == null ? null : _order[from].id;
      _dropFrom = from == null ? null : _toLocalRect(globalTopLeft, size);
    });

    try {
      await ref.read(tileRepositoryProvider).reorder(ids);
    } catch (_) {
      if (!mounted) return;
      // 不假装成功：丢弃局部顺序，让 stream 把落库前的顺序推回来。
      setState(() => _order = const <Tile>[]);
      _toast('排序没保存成功');
    }
  }

  /// 把 feedback 落下时的全局左上角换成网格局部矩形。
  ///
  /// 拖拽结束回调给的是全局坐标，而 [SlotTransition] 吃的是 layoutTiles
  /// 算出的局部 rect——不换算的话磁贴会从屏幕左上角那边飞过来。
  /// 尺寸用格子自己的尺寸而非 0：feedback 松手时是满尺寸的，从一个点长大
  /// 反而多出一次缩放。
  Rect? _toLocalRect(Offset globalTopLeft, Size size) {
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.globalToLocal(globalTopLeft) & size;
  }

  /// TileCard 已经播完离场动画才会调到这里。
  ///
  /// 返回「落库成功了没」。返回 false 时 TileCard 会把已经缩到 0 的磁贴还原
  /// 成可见：这里若只弹个 toast 就走，格子里会留下一块看不见却占位的磁贴。
  Future<bool> _remove(Tile tile) async {
    final RecordType? type = RecordType.fromStorageKey(tile.recordType);
    if (type == null) return false;

    _removing.add(tile.id);
    try {
      await ref.read(tileRepositoryProvider).remove(widget.catId, type);
    } catch (_) {
      // 与 reorder 失败同一套标准：不假装成功。
      if (mounted) _toast('移除没保存成功');
      return false;
    } finally {
      _removing.remove(tile.id);
    }
    if (!mounted) return true;

    // 一块不剩就没有可编辑的对象了，退出编辑态。这里读到的 _order 还是
    // 删除前的列表（_sync 被 _removing 挡着），所以判的是「原本只剩一块」。
    // 抖动不用在这里停：exit() 会让 build 重新派生出「不抖」。
    if (_order.length <= 1) {
      ref.read(tileEditModeProvider.notifier).exit();
    }
    return true;
  }

  Future<void> _toggleSize(Tile tile) async {
    final TileSize next = tile.size == TileSize.wide
        ? TileSize.small
        : TileSize.wide;

    final bool ok;
    try {
      ok = await ref
          .read(tileRepositoryProvider)
          .setSize(widget.catId, tile.id, next);
    } catch (_) {
      // 「放不下」和「写库炸了」要分开提示：前者要用户先腾格子，后者重试就行。
      if (mounted) _toast('尺寸没保存成功');
      return;
    }

    if (!mounted || ok) return;
    _toast('先移除一个');
  }

  void _toast(String message) {
    // 规格动画 30 的猫爪胶囊 Toast 留给里程碑 7 统一替换。
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(borderRadius: AppShapes.pill),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<Tile>> fromDb = ref.watch(tilesProvider(widget.catId));
    final bool editing = ref.watch(tileEditModeProvider);
    // 只订阅 disableAnimations 这一个字段，页面尺寸变化不会重建整个网格。
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);

    // 抖动的启停只在这一处派生，不在进编辑态的入口命令式地开。命令式那版
    // 只对「长按=拖拽开始」这一个入口成立，将来任何第二个入口都会出现
    // 「进了编辑态但磁贴不抖」。
    //
    // 在 build 里调 repeat()/stop() 是安全的：两者都只发 status 通知，
    // _startSimulation 直接写 _value 字段而不走 setter，不会 markNeedsBuild。
    // reduceMotion 时不转：TileCard 在那种情况下根本不挂抖动层，转了没人看。
    if (editing && !reduceMotion) {
      if (!_jiggle.isAnimating) _jiggle.repeat();
    } else if (_jiggle.isAnimating) {
      _jiggle.stop();
    }

    return fromDb.when(
      loading: () => const SizedBox(height: kTileHeight),
      error: (Object e, StackTrace s) => Text('磁贴加载失败：$e'),
      data: (List<Tile> list) {
        _sync(list);
        if (_order.isEmpty) return const _EmptyGrid();

        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final TileLayout layout = layoutTiles(
              tiles: _order,
              width: constraints.maxWidth,
            );

            return SizedBox(
              height: layout.height,
              child: Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  for (final (int i, TileSlot slot) in layout.slots.indexed)
                    SlotTransition(
                      key: ValueKey<String>(slot.tile.id),
                      rect: slot.rect,
                      from: slot.tile.id == _dropId ? _dropFrom : null,
                      reduceMotion: reduceMotion,
                      child: _draggable(
                        index: i,
                        slot: slot,
                        width: constraints.maxWidth,
                        editing: editing,
                        reduceMotion: reduceMotion,
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _draggable({
    required int index,
    required TileSlot slot,
    required double width,
    required bool editing,
    required bool reduceMotion,
  }) {
    final Widget card = TileCard(
      tile: slot.tile,
      accent: widget.accent,
      editing: editing,
      jiggle: _jiggle,
      reduceMotion: reduceMotion,
      onOpenRecord: widget.onOpenRecord,
      onRemove: () => _remove(slot.tile),
      onToggleSize: () => _toggleSize(slot.tile),
    );

    final Widget body = LongPressDraggable<String>(
      data: slot.tile.id,
      // delay 恒为 kLongPressTimeout，编辑态里也不设成 0：磁贴最多能排到
      // 5 行、手机上要竖向滚动，delay 0 会让拖拽识别器抢掉滚动手势。
      delay: kLongPressTimeout,
      onDragStarted: () => _onDragStarted(index),
      onDragUpdate: (DragUpdateDetails d) => _onDragUpdate(d, width),
      // 用 onDraggableCanceled 而不是 onDragEnd：后者在 drag_target.dart:536
      // 被包在 `if (mounted)` 里，拖拽期间 draggable 一旦被卸载就永远不回调，
      // 于是 _dragIndex 永远清不掉、_sync 被永久挡死，页面从此显示上一只猫的
      // 磁贴。卸载路径是现成的——拖拽中另一根手指点 CatSwitcher 换猫，新
      // catId 的 tilesProvider 处于 loading，整个 Stack 被 SizedBox 换掉。
      //
      // onDraggableCanceled（:544-546）没有那道守卫；本项目一个 DragTarget
      // 都没有，wasAccepted 恒为 false，所以它必定回调一次。给的 offset 与
      // DraggableDetails.offset 是同一个 _lastOffset（:981）。
      onDraggableCanceled: (Velocity _, Offset offset) =>
          _onDragEnd(offset, slot.rect.size),
      feedback: _Feedback(size: slot.rect.size, child: card),
      childWhenDragging: const SizedBox.shrink(),
      child: card,
    );

    // 入场错峰只播一次：controller 跑到末态就停住，重排改的只是 delay，
    // flutter_animate 不会因此重播（didUpdateWidget 只在 controller 或总时长
    // 变化时重启）。
    //
    // 这一层必须常驻，不能按 editing 增删：包装层一摘，下面的
    // LongPressDraggable 就换了 Element、State 被重建，而 Draggable 的
    // onDragUpdate / onDragEnd 都带 mounted 守卫——长按抬起磁贴的同一帧正好
    // 进编辑态，拖拽会在那一帧被静默丢掉，表现为「拖了但顺序没变」。
    return body
        .animate(delay: AppDurations.stagger * index)
        .fadeIn(duration: AppDurations.normal)
        .moveY(
          begin: 24,
          end: 0,
          duration: AppDurations.normal,
          curve: AppCurves.smooth,
        )
        .scaleXY(
          begin: 0.92,
          end: 1,
          duration: AppDurations.normal,
          curve: AppCurves.smooth,
        );
  }
}

/// 拖拽中跟着手指的那一层。在 Overlay 里，天然浮在所有磁贴之上；
/// Overlay 不给约束，所以必须显式定尺寸。
class _Feedback extends StatelessWidget {
  const _Feedback({required this.size, required this.child});

  final Size size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);

    return Transform.scale(
      scale: 1.05,
      child: SizedBox.fromSize(
        size: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: AppShapes.tile,
            boxShadow: AppShapes.lifted(palette),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _EmptyGrid extends StatelessWidget {
  const _EmptyGrid();

  @override
  Widget build(BuildContext context) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);

    return SizedBox(
      height: kTileHeight,
      child: Center(
        child: Text(
          '还没有磁贴 · 从下面抽屉添加',
          style: TextStyle(fontSize: 14, color: palette.textSecondary),
        ),
      ),
    );
  }
}

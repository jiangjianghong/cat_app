import 'dart:math' as math;

import 'package:flutter/material.dart';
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

typedef TileRecordOpener =
    void Function({
      required String catId,
      required RecordType type,
      required Rect sourceRect,
    });

/// 抖动幅度：±0.8°。再大就从「等着被整理」变成「坏了」。
const double _kJiggleRadians = 0.8 * math.pi / 180;

/// 抖动那一层的标记。断言「有没有在抖」比去读 Matrix4 稳：
/// 某个相位上正弦值恰好为 0 时读矩阵会误判成「没抖」。
const Key kJiggleKey = ValueKey<String>('tile-jiggle');

/// 抖动相位。
///
/// 取自 id 而非 `Random()`：对同一块磁贴稳定（每次进编辑态一致），块之间
/// 又互不同相。同相位会像机器，异相位才像活的。
double _jigglePhaseFor(String tileId) => (tileId.hashCode % 1000) / 1000;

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
    this.onRemove,
    this.onToggleSize,
    this.reduceMotion = false,
    super.key,
  });

  final Tile tile;
  final Color accent;
  final bool editing;

  /// 父级单个 controller 驱动全部磁贴的抖动，避免每块一个 controller。
  final Animation<double> jiggle;

  final TileRecordOpener? onOpenRecord;

  /// 离场动画播完后才回调，由父级去落库。
  ///
  /// 返回值是「落库成功了没」。返回 false 时本 widget 会把已经缩到 0 的磁贴
  /// 还原成可见——不还原就会留下一块看不见却占着格子的幽灵磁贴。
  final Future<bool> Function()? onRemove;

  final VoidCallback? onToggleSize;
  final bool reduceMotion;

  @override
  ConsumerState<TileCard> createState() => _TileCardState();
}

class _TileCardState extends ConsumerState<TileCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _exit = AnimationController(
    vsync: this,
    duration: AppDurations.normal,
  );

  @override
  void dispose() {
    _exit.dispose();
    super.dispose();
  }

  /// 先播离场、后落库。
  ///
  /// 反过来的话 tilesProvider 会立刻推回新列表、磁贴直接从树上消失，
  /// 离场动画根本没有机会播。
  Future<void> _remove() async {
    // 防重入。✕ 在 Stack 里是 card 的兄弟，不在 _exit 那层 AnimatedBuilder
    // 内部，所以离场那 240ms 里它既不缩小也不失效——连点两次会拿到两个
    // TickerFuture，onRemove 被回调两次，父级就会二次落库、多退一次编辑态。
    if (_exit.isAnimating || _exit.isCompleted) return;
    await _exit.forward();
    if (!mounted) return;

    final Future<bool> Function()? onRemove = widget.onRemove;
    if (onRemove == null) return;

    // 落库失败就把磁贴还原成可见。丢掉这一步的话：动画已经缩到 0、格子还
    // 被占着，而上面那道 _exit.isCompleted 守卫又挡住重试——用户面对的是
    // 一块看不见却占位的幽灵磁贴，且零提示。
    final bool saved = await onRemove();
    if (!saved && mounted) await _exit.reverse();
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

    final TileState? state = ref.watch(
      tileStateProvider((catId: widget.tile.catId, type: type)),
    );

    // 编辑态里单击什么也不做，双击才换尺寸。正因如此，tap 与 doubleTap 共存
    // 带来的那 300ms 单击延迟不可感知；非编辑态不挂双击，开弹窗依旧即时。
    Widget card = CreamCard(
      onTap: widget.editing || widget.onOpenRecord == null
          ? null
          : () => _open(type),
      onDoubleTap: widget.editing ? widget.onToggleSize : null,
      child: TileContent(
        type: type,
        state: state,
        accent: widget.accent,
        isWide: widget.tile.size == TileSize.wide,
      ),
    );

    if (widget.editing && !widget.reduceMotion) {
      // RepaintBoundary 隔离循环动画，不牵连父级重绘——性能预算的硬要求。
      card = RepaintBoundary(
        key: kJiggleKey,
        child: AnimatedBuilder(
          animation: widget.jiggle,
          builder: (BuildContext context, Widget? child) => Transform.rotate(
            angle:
                _kJiggleRadians *
                math.sin(
                  2 *
                      math.pi *
                      (widget.jiggle.value + _jigglePhaseFor(widget.tile.id)),
                ),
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
        if (widget.reduceMotion) {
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
        if (widget.editing)
          Positioned(
            top: -6,
            right: -6,
            child: _RemoveButton(
              onTap: _remove,
              reduceMotion: widget.reduceMotion,
            ),
          ),
      ],
    );
  }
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

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/shapes.dart';

/// 奶油质感的卡片外壳：圆角 24、暖棕双层阴影、按下时缩到 0.96 并弹簧回弹。
///
/// 回弹用 [SpringSimulation] 而非固定曲线：手指抬起时的初速度会带进模拟，
/// 快按快放和慢按慢放的手感因此不同——这是「果冻感」的来源，
/// 用 Curves.easeOut 做不出来。
class CreamCard extends StatefulWidget {
  const CreamCard({
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onDoubleTap,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.border,
    super.key,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onDoubleTap;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final BoxBorder? border;

  @override
  State<CreamCard> createState() => _CreamCardState();
}

class _CreamCardState extends State<CreamCard>
    with SingleTickerProviderStateMixin {
  /// unbounded 让弹簧可以越过 1.0 轻微过冲。
  late final AnimationController _scale = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );

  bool _pressed = false;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) _scale.value = 1;
  }

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  void _down(_) {
    setState(() => _pressed = true);
    if (_reduceMotion) return;
    _scale.animateTo(
      0.96,
      duration: AppDurations.micro,
      curve: AppCurves.smooth,
    );
  }

  void _up() {
    setState(() => _pressed = false);
    if (_reduceMotion) return;
    _scale.animateWith(SpringSimulation(AppCurves.spring, _scale.value, 1, 0));
  }

  @override
  Widget build(BuildContext context) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);

    return GestureDetector(
      // 卡片内距那一圈没有子 widget，而 AnimatedContainer 的 decoration 与
      // padding 都不参与命中测试——默认的 deferToChild 会让整圈边缘变成死点，
      // 点击穿到祖先去。首页编辑态里那个祖先正好是「点空白处退出」的退出层，
      // 于是点磁贴边缘会误退出编辑态。
      behavior: HitTestBehavior.opaque,
      onTapDown: _down,
      onTapUp: (_) => _up(),
      onTapCancel: _up,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      // 双击必须挂在同一个 GestureDetector 上：单个识别器组内部会自行协调
      // tap 与 doubleTap，套两层则两个识别器进同一竞技场互抢，双击可能永远不触发。
      onDoubleTap: widget.onDoubleTap,
      child: AnimatedBuilder(
        animation: _scale,
        builder: (BuildContext context, Widget? child) =>
            Transform.scale(scale: _scale.value, child: child),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: AppShapes.tile,
            border: widget.border,
          ),
          child: AnimatedContainer(
            duration: _reduceMotion ? Duration.zero : AppDurations.micro,
            padding: widget.padding,
            decoration: BoxDecoration(
              color: widget.color ?? palette.surface,
              borderRadius: AppShapes.tile,
              boxShadow: _pressed
                  ? AppShapes.pressed(palette)
                  : AppShapes.soft(palette),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

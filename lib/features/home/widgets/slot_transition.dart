import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../core/theme/motion.dart';

/// 把子节点定位到 [rect]，并在 [rect] 变化时用弹簧补间过去。
/// 产出的是 `Positioned`，所以必须直接放在 `Stack` 里。
///
/// 不用 `AnimatedPositioned`：它只吃 `Curve`，而规格把 `spring` 明确
/// 指给了「磁贴落位」。这里用一个 0→1 的 unbounded controller 配
/// [SpringSimulation]，再 `Rect.lerp`——欠阻尼会让 value 过冲到 1.06
/// 左右（ζ = 26 / (2√380) ≈ 0.67，阶跃过冲 exp(−πζ/√(1−ζ²)) ≈ 6%），
/// `Rect.lerp` 在 t > 1 时正常外插，果冻感就出来了。
class SlotTransition extends StatefulWidget {
  const SlotTransition({
    required this.rect,
    required this.child,
    this.from,
    this.reduceMotion = false,
    super.key,
  });

  final Rect rect;

  /// 松手落位时的起点。给了就从这里弹回 [rect]，避免 feedback
  /// 原地消失、真磁贴在别处闪现的接缝。
  final Rect? from;

  final bool reduceMotion;
  final Widget child;

  @override
  State<SlotTransition> createState() => _SlotTransitionState();
}

class _SlotTransitionState extends State<SlotTransition>
    with SingleTickerProviderStateMixin {
  /// unbounded 让弹簧可以越过 1.0 轻微过冲。
  late final AnimationController _spring =
      AnimationController.unbounded(vsync: this, value: 1);

  late Rect _from;
  late Rect _to;

  /// 此刻真正占据的矩形。
  ///
  /// 停下后直接返回 [_to] 而不是继续插值：[SpringSimulation.isDone] 留了
  /// 1e-3 的收敛容差，插值结果会永远差零点几个像素，而落位必须是准的。
  Rect get _current =>
      _spring.isAnimating ? Rect.lerp(_from, _to, _spring.value)! : _to;

  @override
  void initState() {
    super.initState();
    _to = widget.rect;
    _from = widget.from ?? widget.rect;
    // 首帧：给了 from 就从 from 弹向 rect，否则直接吸附、不播入场动画。
    if (widget.from != null) _run();
  }

  @override
  void didUpdateWidget(covariant SlotTransition old) {
    super.didUpdateWidget(old);
    if (old.rect == widget.rect && old.from == widget.from) return;

    // 起点取「当前实际位置」而不是旧的目标位置：连续换位时不会回跳。
    // from 这一帧才给出时以它为准——松手瞬间真磁贴要接住 feedback。
    final Rect? handoff = widget.from != old.from ? widget.from : null;
    _from = handoff ?? _current;
    _to = widget.rect;
    _run();
  }

  void _run() {
    _spring.value = 0;
    if (widget.reduceMotion) {
      // 短促、无过冲。不用 Curves.linear 是为了守住「全 App 只用
      // AppCurves 四条曲线」这条纪律。
      _spring.animateTo(
        1,
        duration: AppDurations.micro,
        curve: AppCurves.smooth,
      );
      return;
    }
    _spring.animateWith(SpringSimulation(AppCurves.spring, 0, 1, 0));
  }

  @override
  void dispose() {
    _spring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _spring,
      builder: (BuildContext context, Widget? child) => Positioned.fromRect(
        rect: _current,
        child: child!,
      ),
      child: widget.child,
    );
  }
}

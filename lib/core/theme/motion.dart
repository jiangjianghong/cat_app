import 'package:flutter/animation.dart';

/// 全 App 只使用这四条曲线。
///
/// 动效手感的统一性来自曲线的克制而非丰富：一旦每个页面各用各的
/// `Curves.xxx`，动画再多也会显得杂乱。新增动画时从这四条里选，
/// 确实不合适再讨论是否扩充。
abstract final class AppCurves {
  /// 弹簧：按下回弹、磁贴落位、抽屉吸附。
  ///
  /// damping 26 相对 stiffness 380 属于欠阻尼，会有一次轻微过冲——
  /// 这正是「果冻感」的来源。
  static const SpringDescription spring =
      SpringDescription(mass: 1, stiffness: 380, damping: 26);

  /// 强调：页面转场、容器变形。起步快、收尾长。
  static const Cubic emphasized = Cubic(0.2, 0.0, 0.0, 1.0);

  /// 通用：位移与淡入。
  static const Curve smooth = Curves.easeOutCubic;

  /// 轻柔：呼吸、漂移等无限循环动画。两端都缓，循环处不会有顿挫。
  static const Curve gentle = Curves.easeInOutSine;
}

/// 时长四档，外加错峰步长。
abstract final class AppDurations {
  /// 微交互：按下、涟漪。
  static const Duration micro = Duration(milliseconds: 120);

  /// 常规：淡入、位移。
  static const Duration normal = Duration(milliseconds: 240);

  /// 转场：页面切换、容器变形。
  static const Duration transition = Duration(milliseconds: 400);

  /// 切猫：整页主题色过渡。
  static const Duration catSwitch = Duration(milliseconds: 700);

  /// 错峰入场时每个元素之间的延迟步长。
  static const Duration stagger = Duration(milliseconds: 40);

  /// 循环类动画（呼吸、光晕）的一个周期。
  static const Duration breath = Duration(milliseconds: 1600);
}

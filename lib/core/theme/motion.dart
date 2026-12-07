import 'package:flutter/animation.dart';

/// 统一的动效曲线与时长定义。
///
/// 动效手感的统一性来自曲线的克制而非随意拼凑：优先从这里挑选合适曲线，
/// 避免各页面各自散落临时 `Curves.xxx`。
abstract final class AppCurves {
  /// 弹簧：按下回弹、磁贴落位。
  ///
  /// damping 26 相对 stiffness 380 属于欠阻尼，会有一次轻微过冲——
  /// 这正是「果冻感」的来源。
  static const SpringDescription spring =
      SpringDescription(mass: 1, stiffness: 380, damping: 26);

  /// 强调：页面转场、局部展开。起步快、收尾长。
  static const Cubic emphasized = Cubic(0.2, 0.0, 0.0, 1.0);

  /// 底部弹窗滑入与滑出：起步干脆、尾段顺滑柔和减速。
  static const Cubic sheet = Cubic(0.32, 0.72, 0.0, 1.0);

  /// 底部抽屉展开/收起：起步轻柔跟手、中段顺滑、尾段柔和长减速，避免生硬直冲。
  static const Cubic drawer = Cubic(0.22, 0.24, 0.10, 1.0);

  /// 通用：位移与淡入。
  static const Curve smooth = Curves.easeOutCubic;

  /// 轻柔：呼吸、漂移等无限循环动画。两端都缓，循环处不会有顿挫。
  static const Curve gentle = Curves.easeInOutSine;
}

/// 时长档位，外加错峰步长。
abstract final class AppDurations {
  /// 微交互：按下、涟漪。
  static const Duration micro = Duration(milliseconds: 120);

  /// 常规：淡入、位移、轻触反馈。
  static const Duration normal = Duration(milliseconds: 240);

  /// 底部弹窗滑出时长。
  static const Duration sheetDismiss = Duration(milliseconds: 280);

  /// 转场：页面切换。
  static const Duration transition = Duration(milliseconds: 400);

  /// 底部弹窗滑入时长。
  static const Duration sheetEnter = Duration(milliseconds: 420);

  /// 切猫：整页主题色过渡。
  static const Duration catSwitch = Duration(milliseconds: 700);

  /// 错峰入场时每个元素之间的延迟步长。
  static const Duration stagger = Duration(milliseconds: 40);

  /// 循环类动画（呼吸、光晕）的一个周期。
  static const Duration breath = Duration(milliseconds: 1600);
}

import 'package:flutter/widgets.dart';

import 'colors.dart';

/// 全 App 的圆角与阴影规格。
abstract final class AppShapes {
  /// 磁贴、卡片。
  static const BorderRadius tile = BorderRadius.all(Radius.circular(24));

  /// 记录弹窗顶部。
  static const BorderRadius sheet =
      BorderRadius.vertical(top: Radius.circular(32));

  /// 芯片。
  static const BorderRadius chip = BorderRadius.all(Radius.circular(16));

  /// 胶囊按钮。
  static const BorderRadius pill = BorderRadius.all(Radius.circular(999));

  /// 暖棕双层阴影。近层贴合轮廓，远层负责扩散的柔和感。
  static List<BoxShadow> soft(CreamPalette palette) => <BoxShadow>[
        BoxShadow(
          color: palette.shadowNear,
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
        BoxShadow(
          color: palette.shadowFar,
          blurRadius: 24,
          offset: const Offset(0, 8),
        ),
      ];

  /// 按下时收紧的阴影，配合 scale 0.96 制造「压下去」的错觉。
  static List<BoxShadow> pressed(CreamPalette palette) => <BoxShadow>[
        BoxShadow(
          color: palette.shadowNear,
          blurRadius: 4,
          offset: const Offset(0, 1),
        ),
      ];

  /// 拖拽抬起时加深的阴影，配合 scale 1.05 制造「拿起来」的错觉。
  static List<BoxShadow> lifted(CreamPalette palette) => <BoxShadow>[
        BoxShadow(
          color: palette.shadowNear,
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
        BoxShadow(
          color: palette.shadowFar,
          blurRadius: 40,
          offset: const Offset(0, 16),
        ),
      ];
}

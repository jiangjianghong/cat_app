import 'package:flutter/material.dart';

import 'colors.dart';

/// 由调色板与该猫的主题色组装 ThemeData。
///
/// 猫咪主题色是参数而非常量：切猫时整页色调要跟着变，所以主题本身
/// 必须能按 accent 重建。
ThemeData buildAppTheme({
  required Brightness brightness,
  required Color accent,
}) {
  final CreamPalette palette = CreamPalette.of(brightness);
  final bool isDark = brightness == Brightness.dark;

  final Color onPrimary =
      ThemeData.estimateBrightnessForColor(accent) == Brightness.light
      ? CreamPalette.light.textPrimary
      : Colors.white;
  final Color buttonForeground = isDark
      ? accent
      : Color.lerp(accent, palette.textPrimary, 0.58)!;

  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
  ).copyWith(
    primary: accent,
    onPrimary: onPrimary,
    surface: palette.surface,
    onSurface: palette.textPrimary,
    error: palette.overdue,
  );

  final Typography typography =
      Typography.material2021(platform: TargetPlatform.android);
  final TextTheme text = (isDark ? typography.white : typography.black).apply(
    bodyColor: palette.textPrimary,
    displayColor: palette.textPrimary,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.background,
    canvasColor: palette.background,
    dividerColor: palette.divider,
    textTheme: text,
    splashFactory: InkSparkle.splashFactory,
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: buttonForeground),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(foregroundColor: buttonForeground),
    ),
    // 磁贴自己画阴影，Material 的默认高度阴影是黑色的，必须关掉
    cardTheme: CardThemeData(
      elevation: 0,
      color: palette.surface,
      margin: EdgeInsets.zero,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: palette.background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      foregroundColor: palette.textPrimary,
    ),
  );
}

import 'package:flutter/widgets.dart';

/// 奶油治愈系调色板。
///
/// 浅色与深色各一套语义化 token，UI 层只引用语义名（如 [textSecondary]），
/// 不直接写死色值，这样切换深色模式与将来调整配色都只改这一个文件。
@immutable
class CreamPalette {
  const CreamPalette({
    required this.background,
    required this.surface,
    required this.surfaceVariant,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.divider,
    required this.overdue,
    required this.done,
    required this.shadowNear,
    required this.shadowFar,
  });

  /// 页面底色。
  final Color background;

  /// 磁贴、卡片、弹窗的表面色。
  final Color surface;

  /// 次级表面，用于芯片、分组底等。
  final Color surfaceVariant;

  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color divider;

  /// 逾期状态。柔红而非刺眼的正红——不制造焦虑。
  final Color overdue;

  /// 完成状态。
  final Color done;

  /// 双层阴影的近距离层。
  final Color shadowNear;

  /// 双层阴影的远距离扩散层。
  final Color shadowFar;

  static const CreamPalette light = CreamPalette(
    background: Color(0xFFFAF6F0),
    surface: Color(0xFFFFFFFF),
    surfaceVariant: Color(0xFFF3EDE4),
    textPrimary: Color(0xFF4A4238),
    textSecondary: Color(0xFF8B8178),
    textTertiary: Color(0xFFB5ADA3),
    divider: Color(0xFFEDE5DA),
    overdue: Color(0xFFD96C6C),
    done: Color(0xFF8FB88A),
    // 阴影用暖棕的低透明度，绝不用黑色——这是奶油质感的关键。
    shadowNear: Color(0x0D8B6F4E),
    shadowFar: Color(0x0A8B6F4E),
  );

  /// 深色模式用暖黑而非纯黑，保持同一套温度感。
  static const CreamPalette dark = CreamPalette(
    background: Color(0xFF1A1714),
    surface: Color(0xFF26211C),
    surfaceVariant: Color(0xFF302A24),
    textPrimary: Color(0xFFF0E9E0),
    textSecondary: Color(0xFFB0A79C),
    textTertiary: Color(0xFF7A7268),
    divider: Color(0xFF3A332C),
    overdue: Color(0xFFE88585),
    done: Color(0xFFA3C99E),
    shadowNear: Color(0x33000000),
    shadowFar: Color(0x1F000000),
  );

  static CreamPalette of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;
}

/// 猫咪主题色池（浅色模式）。
///
/// 每只猫在 `cats.themeColorIndex` 里存的是**索引**而非色值，
/// 这样调整配色或切换深色模式时，所有猫的主题色会整体跟随映射。
const List<Color> catThemePalette = <Color>[
  Color(0xFFE8A87C), // 0 奶橘
  Color(0xFFA8C3A0), // 1 豆绿
  Color(0xFF7B9EA8), // 2 雾蓝
  Color(0xFFD4A5A5), // 3 藕粉
  Color(0xFFC3B091), // 4 燕麦
  Color(0xFFA99BC1), // 5 薰衣草
];

/// 猫咪主题色的中文名称，与 [catThemePalette] 一一对应。
const List<String> catThemeColorNames = <String>[
  '奶橘',
  '豆绿',
  '雾蓝',
  '藕粉',
  '燕麦',
  '薰衣草',
];

/// 猫咪主题色池（深色模式）。统一提亮约 12% 以在暖黑背景上保持对比度。
const List<Color> catThemePaletteDark = <Color>[
  Color(0xFFF0B98C),
  Color(0xFFBCD4B4),
  Color(0xFF8FB2BC),
  Color(0xFFE4B9B9),
  Color(0xFFD5C4A5),
  Color(0xFFBCAED5),
];

/// 按索引取猫咪主题色。
///
/// 索引越界时取模回退而非抛异常——数据库里的值可能来自旧版本或将来的同步，
/// 一个坏索引不该让整个首页崩掉。Dart 的 `%` 对负数返回非负，负索引同样安全。
Color catThemeColor(int index, {required bool isDark}) {
  final List<Color> palette = isDark ? catThemePaletteDark : catThemePalette;
  return palette[index % palette.length];
}

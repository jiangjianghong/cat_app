import 'package:cat_app/core/theme/colors.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('猫咪主题色池', () {
    test('浅色与深色调色板长度一致且为 6', () {
      expect(catThemePalette.length, 6);
      expect(catThemePaletteDark.length, catThemePalette.length);
    });

    test('索引越界时取模回退，不抛异常', () {
      expect(catThemeColor(6, isDark: false), catThemeColor(0, isDark: false));
      expect(catThemeColor(7, isDark: false), catThemeColor(1, isDark: false));
      expect(() => catThemeColor(9999, isDark: false), returnsNormally);
    });

    test('负索引同样安全', () {
      expect(() => catThemeColor(-1, isDark: false), returnsNormally);
      expect(catThemeColor(-1, isDark: false), catThemePalette[5]);
    });

    test('深色模式取深色池且与浅色不同', () {
      expect(catThemeColor(0, isDark: true), catThemePaletteDark[0]);
      expect(
        catThemeColor(0, isDark: true),
        isNot(catThemeColor(0, isDark: false)),
      );
    });
  });

  group('CreamPalette', () {
    test('按 Brightness 取到对应的一套', () {
      expect(CreamPalette.of(Brightness.light), CreamPalette.light);
      expect(CreamPalette.of(Brightness.dark), CreamPalette.dark);
    });

    test('阴影不使用黑色（浅色模式）', () {
      // 奶油质感的关键约束：浅色下阴影必须是暖棕而非黑。
      expect(CreamPalette.light.shadowNear.r, greaterThan(0));
      expect(CreamPalette.light.shadowNear.g, greaterThan(0));
      expect(CreamPalette.light.shadowNear.b, greaterThan(0));
    });
  });
}

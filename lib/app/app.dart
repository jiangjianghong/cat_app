import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/theme/colors.dart';
import '../features/home/home_page.dart';

class CatApp extends StatelessWidget {
  const CatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '猫咪档案',
      debugShowCheckedModeBanner: false,
      // 首页会按当前猫的主题色再包一层 Theme，这里只提供兜底
      theme: buildAppTheme(
        brightness: Brightness.light,
        accent: catThemePalette[0],
      ),
      darkTheme: buildAppTheme(
        brightness: Brightness.dark,
        accent: catThemePaletteDark[0],
      ),
      home: const HomePage(),
    );
  }
}

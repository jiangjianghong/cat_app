import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/motion.dart';
import '../../data/db/database.dart';
import '../../data/providers.dart';
import '../../data/seed_service.dart';
import '../../data/models/record_type.dart';
import '../drawer/category_drawer.dart';
import '../record/record_sheet.dart';
import 'widgets/cat_switcher.dart';
import 'widgets/tile_grid.dart';

/// 开发期种子。计划 3 实现首次启动引导后删除。
final FutureProvider<void> seedProvider = FutureProvider<void>((Ref ref) async {
  await SeedService(
    ref.watch(catRepositoryProvider),
    ref.watch(recordRepositoryProvider),
  ).seedIfEmpty();
});

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(seedProvider);

    final Cat? cat = ref.watch(selectedCatProvider);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accent = cat == null
        ? catThemeColor(0, isDark: isDark)
        : catThemeColor(cat.themeColorIndex, isDark: isDark);

    // 切猫时整页色调过渡：把 accent 喂给 ColorTween，主题随之重建，
    // 背景、磁贴描边、进度环会一起平滑变色，而不是「啪」地跳过去。
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: accent),
      duration: AppDurations.catSwitch,
      curve: AppCurves.emphasized,
      builder: (BuildContext context, Color? animated, Widget? child) {
        return Theme(
          data: buildAppTheme(
            brightness: Theme.of(context).brightness,
            accent: animated ?? accent,
          ),
          child: _HomeScaffold(cat: cat, accent: animated ?? accent),
        );
      },
    );
  }
}

class _HomeScaffold extends StatelessWidget {
  const _HomeScaffold({required this.cat, required this.accent});

  final Cat? cat;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);

    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: cat == null
            ? _Empty(palette: palette)
            : Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  CustomScrollView(
                    slivers: <Widget>[
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                          child: _Greeting(cat: cat!, palette: palette),
                        ),
                      ),
                      const SliverToBoxAdapter(child: CatSwitcher()),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
                        sliver: SliverToBoxAdapter(
                          child: TileGrid(
                            catId: cat!.id,
                            accent: accent,
                            onOpenRecord:
                                ({
                                  required String catId,
                                  required RecordType type,
                                  required Rect sourceRect,
                                }) {
                                  showRecordSheet(
                                    context,
                                    catId: catId,
                                    type: type,
                                    sourceRect: sourceRect,
                                  );
                                },
                          ),
                        ),
                      ),
                    ],
                  ),
                  CategoryDrawer(
                    catId: cat!.id,
                    onOpenRecord: (RecordType type) {
                      showRecordSheet(context, catId: cat!.id, type: type);
                    },
                  ),
                ],
              ),
      ),
    );
  }
}

class _Greeting extends StatelessWidget {
  const _Greeting({required this.cat, required this.palette});

  final Cat cat;
  final CreamPalette palette;

  @override
  Widget build(BuildContext context) {
    return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              cat.name,
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: palette.textPrimary,
              ),
            ),
            if (cat.birthday != null)
              Text(
                _age(DateTime.fromMillisecondsSinceEpoch(cat.birthday!)),
                style: TextStyle(fontSize: 13, color: palette.textSecondary),
              ),
          ],
        )
        .animate()
        .fadeIn(duration: AppDurations.normal)
        .moveY(begin: -8, end: 0, curve: AppCurves.smooth);
  }

  static String _age(DateTime birthday) {
    final DateTime now = DateTime.now();
    int months = (now.year - birthday.year) * 12 + now.month - birthday.month;
    if (now.day < birthday.day) months--;
    if (months < 0) months = 0;
    final int years = months ~/ 12;
    final int rest = months % 12;
    if (years == 0) return '$rest 个月';
    if (rest == 0) return '$years 岁';
    return '$years 岁 $rest 个月';
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.palette});

  final CreamPalette palette;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.pets, size: 56, color: palette.textTertiary)
              .animate(
                onPlay: (AnimationController c) => c.repeat(reverse: true),
              )
              .scaleXY(
                begin: 1,
                end: 1.08,
                duration: AppDurations.breath,
                curve: AppCurves.gentle,
              ),
          const SizedBox(height: 16),
          Text(
            '还没有猫咪',
            style: TextStyle(fontSize: 15, color: palette.textSecondary),
          ),
        ],
      ),
    );
  }
}

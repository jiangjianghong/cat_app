import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/motion.dart';
import '../../../data/db/database.dart';
import '../../../data/providers.dart';

/// 顶部横向猫咪切换条。
class CatSwitcher extends ConsumerWidget {
  const CatSwitcher({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<Cat> cats = ref.watch(catsProvider).value ?? const <Cat>[];
    final Cat? selected = ref.watch(selectedCatProvider);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    // 只有一只猫时切换器没有意义，把空间还给内容。
    if (cats.length < 2) return const SizedBox.shrink();

    return SizedBox(
      height: 72,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: cats.length,
        separatorBuilder: (BuildContext context, int index) =>
            const SizedBox(width: 14),
        itemBuilder: (BuildContext context, int i) {
          final Cat cat = cats[i];
          return _Avatar(
            cat: cat,
            isSelected: cat.id == selected?.id,
            isDark: isDark,
            onTap: () =>
                ref.read(selectedCatIdProvider.notifier).select(cat.id),
          )
              .animate(delay: AppDurations.stagger * i)
              .fadeIn(duration: AppDurations.normal)
              .scaleXY(begin: 0.7, end: 1, curve: AppCurves.smooth);
        },
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.cat,
    required this.isSelected,
    required this.isDark,
    required this.onTap,
  });

  final Cat cat;
  final bool isSelected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);
    final Color tone = catThemeColor(cat.themeColorIndex, isDark: isDark);

    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AnimatedContainer(
            duration: AppDurations.normal,
            curve: AppCurves.smooth,
            width: isSelected ? 46 : 40,
            height: isSelected ? 46 : 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: tone.withValues(alpha: isSelected ? 1 : 0.35),
              border: isSelected
                  ? Border.all(color: palette.surface, width: 2.5)
                  : null,
              boxShadow: isSelected
                  ? <BoxShadow>[
                      BoxShadow(
                        color: tone.withValues(alpha: 0.4),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            alignment: Alignment.center,
            // 头像图片在计划 3（猫咪编辑）接入，现在用名字首字兜底
            child: Text(
              cat.name.isEmpty ? '猫' : cat.name.characters.first,
              style: TextStyle(
                color: isSelected ? Colors.white : palette.textSecondary,
                fontWeight: FontWeight.w600,
                fontSize: isSelected ? 18 : 15,
              ),
            ),
          ),
          const SizedBox(height: 5),
          AnimatedDefaultTextStyle(
            duration: AppDurations.normal,
            style: TextStyle(
              fontSize: 11,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
              color:
                  isSelected ? palette.textPrimary : palette.textTertiary,
            ),
            child: Text(cat.name),
          ),
        ],
      ),
    );
  }
}

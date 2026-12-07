import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/motion.dart';
import '../../../data/db/database.dart';
import '../../../data/providers.dart';
import '../../cat/widgets/stored_photo.dart';

/// 顶部横向猫咪切换条。
class CatSwitcher extends ConsumerStatefulWidget {
  const CatSwitcher({this.onOpenProfile, this.onAddCat, super.key});

  final ValueChanged<Cat>? onOpenProfile;
  final VoidCallback? onAddCat;

  @override
  ConsumerState<CatSwitcher> createState() => _CatSwitcherState();
}

class _CatSwitcherState extends ConsumerState<CatSwitcher>
    with SingleTickerProviderStateMixin {
  final GlobalKey _viewportKey = GlobalKey();
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  String? _pulsingCat;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _pulse.stop();
      _pulse.value = 1;
      _pulsingCat = null;
    }
  }

  void _select(Cat cat, Cat? selected, BuildContext avatarContext) {
    if (cat.id == selected?.id) {
      widget.onOpenProfile?.call(cat);
      return;
    }
    ref.read(selectedCatIdProvider.notifier).select(cat.id);
    if (MediaQuery.disableAnimationsOf(context)) return;

    // 仅当被点击的头像有部分超出横向可视区域时，平滑滚入视野，避免原地跳动。
    final RenderObject? viewport = _viewportKey.currentContext
        ?.findRenderObject();
    final RenderObject? avatar = avatarContext.findRenderObject();
    if (viewport is RenderBox &&
        avatar is RenderBox &&
        viewport.hasSize &&
        avatar.hasSize) {
      final double viewLeft = viewport.localToGlobal(Offset.zero).dx;
      final double viewRight = viewLeft + viewport.size.width;
      final double itemLeft = avatar.localToGlobal(Offset.zero).dx;
      final double itemRight = itemLeft + avatar.size.width;
      if (itemLeft < viewLeft + 8 || itemRight > viewRight - 8) {
        Scrollable.ensureVisible(
          avatarContext,
          alignment: 0.5,
          duration: AppDurations.normal,
          curve: AppCurves.smooth,
        );
      }
    }

    setState(() => _pulsingCat = cat.id);
    _pulse.forward(from: 0);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<Cat> cats = ref.watch(catsProvider).value ?? const <Cat>[];
    final Cat? selected = ref.watch(selectedCatProvider);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);

    if (cats.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      key: _viewportKey,
      height: 56 + MediaQuery.textScalerOf(context).scale(11) * 1.5,
      child: ListView.separated(
        clipBehavior: Clip.none,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: cats.length + 1,
        separatorBuilder: (BuildContext context, int index) =>
            const SizedBox(width: 14),
        itemBuilder: (BuildContext context, int i) {
          if (i == cats.length) {
            return _AddCat(onTap: widget.onAddCat);
          }
          final Cat cat = cats[i];
          final Widget avatar = Builder(
            builder: (avatarContext) => _Avatar(
              cat: cat,
              isSelected: cat.id == selected?.id,
              isDark: isDark,
              onTap: () => _select(cat, selected, avatarContext),
            ),
          );
          if (reduceMotion) return avatar;
          return AnimatedBuilder(
                animation: _pulse,
                child: avatar,
                builder: (context, child) {
                  final double pulse =
                      _pulsingCat == cat.id && !_pulse.isCompleted
                      ? math
                            .sin(
                              math.pi * AppCurves.smooth.transform(_pulse.value),
                            )
                            .clamp(0.0, 1.0)
                      : 0.0;
                  return Transform.scale(
                    key: ValueKey('cat-focus-${cat.id}'),
                    scale: 1 + pulse * 0.08,
                    child: child,
                  );
                },
              )
              .animate(delay: AppDurations.stagger * i)
              .fadeIn(duration: AppDurations.normal)
              .scaleXY(begin: 0.86, end: 1, curve: AppCurves.smooth);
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
    final Duration duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppDurations.normal;

    final bool hasAvatar =
        cat.avatarPath != null && cat.avatarPath!.isNotEmpty;
    final Color selectedForeground =
        ThemeData.estimateBrightnessForColor(tone) == Brightness.light
        ? CreamPalette.light.textPrimary
        : Colors.white;
    final Widget initial = Text(
      cat.name.isEmpty ? '猫' : cat.name.characters.first,
      style: TextStyle(
        color: isSelected
            ? selectedForeground
            : hasAvatar
            ? palette.textPrimary
            : palette.textSecondary,
        fontWeight: FontWeight.w600,
        fontSize: isSelected ? 18 : 15,
      ),
    );
    return Semantics(
      container: true,
      label: isSelected ? '查看${cat.name}档案' : '切换到${cat.name}',
      button: true,
      selected: isSelected,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          key: ValueKey('cat-avatar-${cat.id}'),
          width: 64,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AnimatedContainer(
                duration: duration,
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
                child: cat.avatarPath == null || cat.avatarPath!.isEmpty
                    ? initial
                    : ClipOval(
                        child: SizedBox.expand(
                          child: StoredPhoto(
                            path: cat.avatarPath!,
                            fallback: initial,
                          ),
                        ),
                      ),
              ),
              const SizedBox(height: 5),
              AnimatedDefaultTextStyle(
                duration: duration,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                  color: isSelected
                      ? palette.textPrimary
                      : palette.textTertiary,
                ),
                child: Text(
                  cat.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddCat extends StatelessWidget {
  const _AddCat({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);
    return Semantics(
      label: '添加猫咪',
      button: true,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 64,
          child: Column(
            children: <Widget>[
              SizedBox.square(
                dimension: 46,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: palette.surfaceVariant,
                  ),
                  child: Icon(Icons.add, color: palette.textSecondary),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                '添加猫咪',
                style: TextStyle(fontSize: 11, color: palette.textSecondary),
                maxLines: 1,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

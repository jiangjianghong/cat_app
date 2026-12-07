import 'package:flutter/material.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/motion.dart';
import '../../../core/theme/shapes.dart';

/// 编辑态顶部的胶囊条。
///
/// 浮在内容上方而不挤压布局——否则进入编辑态时整页会跳一下。
/// 「双击换尺寸」是无法自发现的手势，这行提示是它唯一的告知途径；
/// 「完成」则是 Windows/Web 预览下唯一确定的退出口（那里没有返回键）。
class EditModeBar extends StatelessWidget {
  const EditModeBar({required this.visible, required this.onDone, super.key});

  final bool visible;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);
    final Duration duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppDurations.normal;

    // 隐藏时整条仍在树里（只是透明并移出视野），必须挡掉命中测试，
    // 否则它会盖在磁贴上偷走点击。
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : const Offset(0, -1.5),
        duration: duration,
        curve: AppCurves.emphasized,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: duration,
          // 必须显式给曲线：ImplicitlyAnimatedWidget 默认 Curves.linear，
          // 不写就会和上面 AnimatedSlide 的 emphasized 不同步，也破了
          // 「全 App 只用 AppCurves 四条曲线」这条纪律。
          curve: AppCurves.emphasized,
          child: _bar(palette),
        ),
      ),
    );
  }

  Widget _bar(CreamPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: AppShapes.pill,
          boxShadow: AppShapes.soft(palette),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: <Widget>[
              TextButton(onPressed: onDone, child: const Text('完成')),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  '拖动排序 · 双击换尺寸',
                  style: TextStyle(fontSize: 13, color: palette.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

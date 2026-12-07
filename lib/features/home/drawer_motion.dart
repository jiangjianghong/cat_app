import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One listenable for the dashboard's backdrop focus/blur depth (shared by
/// the category drawer and tile record sheets), without rebuilding dashboard
/// data providers on every frame.
final drawerMotionProvider = Provider<DrawerMotionController>((ref) {
  final controller = DrawerMotionController();
  ref.onDispose(controller.dispose);
  return controller;
});

class DrawerMotionController extends ChangeNotifier {
  final Map<Object, double> _drawerSources = <Object, double>{};
  final Map<Object, double> _modalSources = <Object, double>{};
  double _drawerProgress = 0;
  double _modalProgress = 0;
  double _progress = 0;
  bool _disposed = false;

  /// Combined focus/blur progress (0..1) across drawer and tile modals.
  double get progress => _progress;

  /// Progress contributed specifically by the category drawer.
  double get drawerProgress => _drawerProgress;

  /// Progress contributed specifically by tile record sheets.
  double get modalProgress => _modalProgress;

  void update(Object owner, double progress) {
    if (_disposed) return;
    final double next = progress.clamp(0.0, 1.0);
    if (next == 0) {
      _drawerSources.remove(owner);
    } else {
      _drawerSources[owner] = next;
    }
    _recompute();
  }

  void updateModal(Object owner, double progress) {
    if (_disposed) return;
    final double next = progress.clamp(0.0, 1.0);
    if (next == 0) {
      _modalSources.remove(owner);
    } else {
      _modalSources[owner] = next;
    }
    _recompute();
  }

  void release(Object owner) {
    if (_disposed) return;
    final bool removedDrawer = _drawerSources.remove(owner) != null;
    final bool removedModal = _modalSources.remove(owner) != null;
    if (!removedDrawer && !removedModal) return;
    _recompute();
  }

  void _recompute() {
    double maxDrawer = 0;
    for (final double v in _drawerSources.values) {
      if (v > maxDrawer) maxDrawer = v;
    }
    double maxModal = 0;
    for (final double v in _modalSources.values) {
      if (v > maxModal) maxModal = v;
    }
    final double nextProgress = math.max(maxDrawer, maxModal);
    if (nextProgress == _progress &&
        maxDrawer == _drawerProgress &&
        maxModal == _modalProgress) {
      return;
    }
    _drawerProgress = maxDrawer;
    _modalProgress = maxModal;
    _progress = nextProgress;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _drawerSources.clear();
    _modalSources.clear();
    super.dispose();
  }
}

/// Put around dashboard content, below the category drawer's gesture barrier.
/// The child is cached and the single blur layer only exists while expanded.
class DrawerHomeTransform extends ConsumerWidget {
  const DrawerHomeTransform({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DrawerMotionController controller = ref.watch(drawerMotionProvider);
    return AnimatedBuilder(
      animation: controller,
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final double progress = controller.progress;
        return Stack(
          fit: StackFit.passthrough,
          children: <Widget>[
            Transform.scale(
              key: const ValueKey('drawer-home-scale'),
              scale: 1 - 0.06 * progress,
              alignment: Alignment.topCenter,
              child: ImageFiltered(
                key: const ValueKey('drawer-home-blur'),
                enabled: progress > 0,
                imageFilter: ui.ImageFilter.blur(
                  sigmaX: 4 * progress,
                  sigmaY: 4 * progress,
                ),
                child: child,
              ),
            ),
            if (progress > 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.10 * progress),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Blurs full-bleed background wallpaper in sync with drawer / tile modal
/// focus depth without scaling the wallpaper edges inward.
class HomeBackdropFocusBlur extends ConsumerWidget {
  const HomeBackdropFocusBlur({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DrawerMotionController controller = ref.watch(drawerMotionProvider);
    return AnimatedBuilder(
      animation: controller,
      child: RepaintBoundary(child: child),
      builder: (BuildContext context, Widget? child) {
        final double progress = controller.progress;
        return ImageFiltered(
          enabled: progress > 0,
          imageFilter: ui.ImageFilter.blur(
            sigmaX: 4 * progress,
            sigmaY: 4 * progress,
          ),
          child: child,
        );
      },
    );
  }
}

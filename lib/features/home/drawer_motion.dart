import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One listenable for the drawer's physical expansion, without rebuilding the
/// dashboard's data providers on every drag frame.
final drawerMotionProvider = Provider<DrawerMotionController>((ref) {
  final controller = DrawerMotionController();
  ref.onDispose(controller.dispose);
  return controller;
});

class DrawerMotionController extends ChangeNotifier {
  Object? _owner;
  double _progress = 0;
  bool _disposed = false;

  double get progress => _progress;

  void update(Object owner, double progress) {
    if (_disposed) return;
    _owner = owner;
    final next = progress.clamp(0.0, 1.0);
    if (next == _progress) return;
    _progress = next;
    notifyListeners();
  }

  void release(Object owner) {
    if (_disposed || !identical(owner, _owner)) return;
    update(owner, 0);
    _owner = null;
  }

  @override
  void dispose() {
    _disposed = true;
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
    return AnimatedBuilder(
      animation: ref.watch(drawerMotionProvider),
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final progress = ref.read(drawerMotionProvider).progress;
        return Stack(
          fit: StackFit.passthrough,
          children: <Widget>[
            Transform.scale(
              key: const ValueKey('drawer-home-scale'),
              scale: 1 - 0.06 * progress,
              alignment: Alignment.topCenter,
              child: ImageFiltered(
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

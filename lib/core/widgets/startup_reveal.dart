import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/colors.dart';
import '../theme/motion.dart';

/// The routed application mounts immediately behind the one-time reveal.
class StartupReveal extends StatefulWidget {
  const StartupReveal({required this.child, super.key});

  final Widget child;

  @override
  State<StartupReveal> createState() => _StartupRevealState();
}

class _StartupRevealState extends State<StartupReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _arrival = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  final List<double> _angles = List<double>.generate(
    3,
    (_) => (math.Random().nextDouble() * 16 - 8) * math.pi / 180,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _started = true;
      _arrival.value = 1;
    } else if (!_started) {
      _started = true;
      _arrival.forward();
    }
  }

  @override
  void dispose() {
    _arrival.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _arrival,
    child: widget.child,
    builder: (context, child) {
      final palette = CreamPalette.of(Theme.of(context).brightness);
      final leave = AppCurves.smooth.transform(
        ((_arrival.value - 0.62) / 0.38).clamp(0.0, 1.0),
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          child!,
          if (!_arrival.isCompleted)
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Opacity(
                    key: const ValueKey('startup-paws'),
                    opacity: 1 - leave,
                    child: ColoredBox(
                      color: palette.background,
                      child: Center(
                        child: Transform.scale(
                          scale: 1 + leave * 0.12,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: List<Widget>.generate(3, (index) {
                              final stamp = AppCurves.emphasized.transform(
                                ((_arrival.value - index * 0.13) / 0.28).clamp(
                                  0.0,
                                  1.0,
                                ),
                              );
                              return Padding(
                                padding: EdgeInsets.only(
                                  left: index == 0 ? 0 : 18,
                                  bottom: index == 1 ? 28 : 0,
                                ),
                                child: Opacity(
                                  opacity: stamp,
                                  child: Transform.rotate(
                                    angle: _angles[index],
                                    child: Transform.scale(
                                      scale: 1.6 - stamp * 0.6,
                                      child: Icon(
                                        Icons.pets_rounded,
                                        size: 40,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

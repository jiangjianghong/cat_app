import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../theme/colors.dart';
import '../theme/motion.dart';
import '../theme/shapes.dart';

PawToastHandle showPawToast(BuildContext context, String message) =>
    PawToast.show(context, message);

/// A short lived overlay owned by its caller. Close it when that caller leaves.
class PawToastHandle {
  PawToastHandle._();

  OverlayEntry? _entry;

  void close() {
    final entry = _entry;
    if (entry == null) return;
    _entry = null;
    if (entry.mounted) entry.remove();
    entry.dispose();
  }
}

abstract final class PawToast {
  static final _active = Expando<PawToastHandle>();

  static PawToastHandle show(BuildContext context, String message) {
    final overlay = Overlay.of(context);
    _active[overlay]?.close();
    final handle = PawToastHandle._();
    final tickerEnabled = TickerMode.getValuesNotifier(context);
    handle._entry = OverlayEntry(
      builder: (context) => Positioned(
        left: 24,
        right: 24,
        bottom: MediaQuery.viewPaddingOf(context).bottom + 84,
        child: IgnorePointer(
          child: Center(
            child: PawToastCapsule(
              message: message,
              tickerEnabled: tickerEnabled,
              onDismissed: handle.close,
            ),
          ),
        ),
      ),
    );
    _active[overlay] = handle;
    overlay.insert(handle._entry!);
    return handle;
  }
}

class PawToastCapsule extends StatefulWidget {
  const PawToastCapsule({
    required this.message,
    required this.onDismissed,
    this.tickerEnabled,
    super.key,
  });

  final String message;
  final VoidCallback onDismissed;
  final ValueListenable<TickerModeData>? tickerEnabled;

  @override
  State<PawToastCapsule> createState() => _PawToastCapsuleState();
}

class _PawToastCapsuleState extends State<PawToastCapsule>
    with SingleTickerProviderStateMixin {
  late final AnimationController _position = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  Timer? _expiry;
  bool _started = false;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    widget.tickerEnabled?.addListener(_onTickerMode);
    _expiry = Timer(const Duration(seconds: 3), _dismiss);
  }

  void _notifyDismissed({required bool defer}) {
    if (!mounted) return;
    if (!defer) {
      widget.onDismissed();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onDismissed();
    });
  }

  void _onTickerMode() {
    if (widget.tickerEnabled?.value.enabled == false && mounted) {
      _dismiss(fromBuildPhase: true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      _position.stop();
      _position.value = 1;
    } else if (!_started) {
      _position.animateWith(SpringSimulation(AppCurves.spring, 0, 1, 0));
    }
    _started = true;
  }

  Future<void> _dismiss({bool fromBuildPhase = false}) async {
    if (_closing || !mounted) return;
    _closing = true;
    _expiry?.cancel();
    if (!fromBuildPhase &&
        !MediaQuery.disableAnimationsOf(context) &&
        widget.tickerEnabled?.value.enabled != false &&
        TickerMode.valuesOf(context).enabled) {
      try {
        await _position
            .animateTo(
              0,
              duration: AppDurations.normal,
              curve: AppCurves.emphasized,
            )
            .orCancel;
      } on TickerCanceled {
        _notifyDismissed(defer: true);
        return;
      }
    }
    _notifyDismissed(defer: fromBuildPhase);
  }

  @override
  void dispose() {
    _expiry?.cancel();
    widget.tickerEnabled?.removeListener(_onTickerMode);
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = CreamPalette.of(Theme.of(context).brightness);
    return Semantics(
      liveRegion: true,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _position,
          child: Material(
            key: const ValueKey('paw-toast'),
            color: palette.textPrimary,
            shape: const RoundedRectangleBorder(borderRadius: AppShapes.pill),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.pets, size: 18, color: palette.surface),
                  const SizedBox(width: 9),
                  Flexible(
                    child: Text(
                      widget.message,
                      style: TextStyle(color: palette.surface, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ),
          builder: (context, child) => Opacity(
            opacity: _position.value.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, (1 - _position.value) * 56),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

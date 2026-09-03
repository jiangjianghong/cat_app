import 'package:flutter/services.dart';

abstract interface class Haptics {
  Future<void> selectionClick();
}

class SystemHaptics implements Haptics {
  const SystemHaptics();

  @override
  Future<void> selectionClick() => HapticFeedback.selectionClick();
}

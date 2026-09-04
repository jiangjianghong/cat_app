import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

abstract interface class Haptics {
  Future<void> selectionClick();
}

class SystemHaptics implements Haptics {
  const SystemHaptics();

  @override
  Future<void> selectionClick() => HapticFeedback.selectionClick();
}

/// 接口、实现与 provider 放在一处。放在 core 而不是 data/providers.dart，
/// 是为了让 core 里的 widget 能直接取用而不反向依赖 data 层。
final Provider<Haptics> hapticsProvider =
    Provider<Haptics>((Ref ref) => const SystemHaptics());

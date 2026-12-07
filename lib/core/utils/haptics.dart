import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

abstract interface class Haptics {
  Future<void> selectionClick();
}

class SystemHaptics implements Haptics {
  const SystemHaptics({this.enabled = true});

  final bool enabled;

  @override
  Future<void> selectionClick() =>
      enabled ? HapticFeedback.selectionClick() : Future<void>.value();
}

/// 触觉反馈全局开关，默认开启，由应用外壳同步用户偏好设置。
class HapticsEnabled extends Notifier<bool> {
  @override
  bool build() => true;

  void setEnabled(bool value) {
    if (state != value) state = value;
  }
}

final NotifierProvider<HapticsEnabled, bool> hapticsEnabledProvider =
    NotifierProvider<HapticsEnabled, bool>(HapticsEnabled.new);

/// 接口、实现与 provider 放在一处。放在 core 而不是 data/providers.dart，
/// 是为了让 core 里的 widget 能直接取用而不反向依赖 data 层。
final Provider<Haptics> hapticsProvider = Provider<Haptics>(
  (Ref ref) => SystemHaptics(enabled: ref.watch(hapticsEnabledProvider)),
);

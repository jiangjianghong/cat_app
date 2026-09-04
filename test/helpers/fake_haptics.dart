import 'package:cat_app/core/utils/haptics.dart';

/// 记次数的假触觉。断言「响了几次」用得到，注入走
/// `hapticsProvider.overrideWithValue(...)`。
class FakeHaptics implements Haptics {
  int clicks = 0;

  @override
  Future<void> selectionClick() async => clicks++;
}

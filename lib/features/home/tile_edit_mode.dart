import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';

/// 首页磁贴编辑态的开关。
///
/// 只放一个 bool。拖拽中的临时顺序留在 `_TileGridState` 的局部 state——
/// 那些字段每帧都变，放进 provider 会让顶部编辑条和抽屉跟着一起重建，
/// 而它们只关心「是否在编辑态」。
final NotifierProvider<TileEditMode, bool> tileEditModeProvider =
    NotifierProvider<TileEditMode, bool>(TileEditMode.new);

class TileEditMode extends Notifier<bool> {
  @override
  bool build() {
    // 切猫时自动退出。放在这里而不是 UI 侧，是为了不依赖某个 widget
    // 「记得」做这件事。
    //
    // 显式写出 `<String?>`：选中 id 本身可空，让 listen 去推断会因为
    // `StateT?` 与 `String?` 撞在一起而失败。
    ref.listen<String?>(selectedCatIdProvider, (String? _, String? _) {
      state = false;
    });
    return false;
  }

  void enter() => state = true;

  void exit() => state = false;
}

import 'package:cat_app/data/providers.dart';
import 'package:cat_app/features/home/tile_edit_mode.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ProviderContainer container;

  setUp(() => container = ProviderContainer());
  tearDown(() => container.dispose());

  test('默认不在编辑态', () {
    expect(container.read(tileEditModeProvider), isFalse);
  });

  test('enter 与 exit 切换状态', () {
    container.read(tileEditModeProvider.notifier).enter();
    expect(container.read(tileEditModeProvider), isTrue);

    container.read(tileEditModeProvider.notifier).exit();
    expect(container.read(tileEditModeProvider), isFalse);
  });

  test('切猫时自动退出编辑态', () {
    // 先建立订阅，否则 provider 不会被初始化、listener 也不会挂上。
    container.listen(tileEditModeProvider, (bool? _, bool _) {});
    container.read(tileEditModeProvider.notifier).enter();
    expect(container.read(tileEditModeProvider), isTrue);

    container.read(selectedCatIdProvider.notifier).select('another-cat');

    expect(
      container.read(tileEditModeProvider),
      isFalse,
      reason: '否则会拿着 A 猫的编辑态操作 B 猫的磁贴',
    );
  });
}

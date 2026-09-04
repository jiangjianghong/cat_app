# 首页磁贴编辑态 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让首页磁贴能长按进入编辑态，在编辑态内拖拽排序、✕ 删除、双击切换 small ↔ wide，并把结果落库。

**Architecture:** 把「顺序 → 坐标」抽成不依赖 widget 树的纯函数 `layoutTiles`，磁贴改用 `Stack` + `Positioned.fromRect` 渲染；让位、落位、换尺寸重排全部成为 `Rect` 变化的副产品，由 `SlotTransition` 用 `SpringSimulation` 补间。编辑态开关是一个全局 bool（`tileEditModeProvider`），拖拽中的临时顺序留在 `_TileGridState` 局部。数据层不改——`TileRepository.reorder` 与 `setSize` 在里程碑 1 已就位。

**Tech Stack:** Flutter 3.44.8 / Dart 3.12.2 · Drift · Riverpod 3 · flutter_animate · `LongPressDraggable` · `SpringSimulation`

**Spec:** `docs/superpowers/specs/2026-09-04-tile-edit-mode-design.md`

---

## Global Constraints

- 所有数据库写操作只能经过 Repository 层，UI 不得直接访问 Drift 表。
- 首页格子上限 8：wide 占 2 格、small 占 1 格。
- 混排留下的半行空位就空着，不把后面的 small 提上来填洞。所见即 `sortOrder`。
- `_order`、`layout.slots`、`insertionIndexFor` 的索引始终共用同一套下标；未知 `recordType` 在同步 `_order` 时就过滤掉。
- 拖拽中（`_dragIndex != null` 或 `_removing` 非空）忽略来自 stream 的列表同步。
- 删除必须先播离场动画、后落库；换尺寸相反，直接落库靠 stream 回流。
- 只使用 `AppCurves` 的四条曲线与 `AppDurations` 的四档时长，不引入新的 `Curves.xxx`。
- 循环动画（抖动）必须包 `RepaintBoundary`，且由**单个** `AnimationController` 驱动全部磁贴。
- `MediaQuery.disableAnimations` 为真时：抖动不播、位移改 `AppDurations.micro` 线性、删除只淡出。
- 所有新增行为先写一个会失败的测试，确认失败原因后再写最小实现。
- 回调参数用 Dart 3 的 wildcard `_`，多个未用参数都写成 `_`（不要 `__`）——`unnecessary_underscores` 会报。
- `ref.listen` 监听可空状态的 provider 时必须显式写类型参数（如 `ref.listen<String?>`），否则 analyzer 报 `could_not_infer`。CFE 比 analyzer 宽松，只跑测试发现不了这类 error。
- **`overrides:` 列表不要写 `<Override>` 类型标注。** 本项目解析到的 riverpod 里 `Override` 不是可用类型（实测 `non_type_as_type_argument`）；全仓库既有测试一律写裸列表字面量。
- **`double` 没有覆写 `clamp`，`num.clamp(num, num)` 静态返回 `num`。** 风格上统一写 `.clamp(0.0, 1.1)`。准确的边界（探针实测）：int **字面量**形式 `.clamp(0, 1.1)` 其实编译得过（clamp 有推断特例把字面量转成 `0.0`）；非字面量才报，如 `const int lo = 0; v.clamp(lo, 1.1)` → `invalid_assignment`。**与 `strict-casts` 无关**，去掉该选项照样报。
- **`pumpAndSettle()` 有两个无限动画雷区，都在 `tile_content.dart` 里：**
  - `state == null` 走 `_Skeleton`（`tile_content.dart:69`），里面是 `.animate(onPlay: (c) => c.repeat()).shimmer(...)`（`:93`）。所以要 `pumpAndSettle` 的测试**必须用内存库覆盖 `databaseProvider`**（`createTestDatabase()`，见 `test/helpers/test_db.dart`）；空库会收敛到静态的 `TileEmpty`（`tile_state.dart:78` → `tile_content.dart:100-117`，纯 `Text`、零 controller）。
  - **`TileCountdown` 且 `isOverdue` 时**（`tile_content.dart:226-236`）label 挂了 `.animate(onPlay: (c) => c.repeat(reverse: true)).fade(...)`，同样无限。**内存库解决不了这个**——种子数据里第一只猫的疫苗就是逾期的，默认磁贴又含疫苗，所以任何用 `seedIfEmpty()` 且渲染完整网格的测试都不能用 `pumpAndSettle`。
  - 既有做法参考 `test/features/home_page_test.dart` 的 `pumpApp`：用 `for (int i = 0; i < 5; i++) await tester.pump(const Duration(milliseconds: 300));` 代替 settle，注释里写明了原因。弹簧落位约 300–400ms，删除离场是 `AppDurations.normal` 240ms。
- **测试体里 `await` drift 的 Future 会永久挂死**，症状是 `did not complete` 而不是断言失败。`AutomatedTestWidgetsFlutterBinding.runTest` 只 `fakeAsync.flushMicrotasks()`（`binding.dart:2506`）、**不跑 timer**，而 drift 的 query stream 会排 timer。widget 树**内部**的数据库调用不受影响（`pump(duration)` 会 elapse 假时钟）。解法：测试体里的数据库读写一律包 `tester.runAsync(...)`。
- **不带时长的 `pump()` 不会烧掉 flutter_animate 的零延迟 Timer**，测试尾巴会报 `A Timer is still pending even after the widget tree was disposed`。`_AnimateState._restart` 用 `Future.delayed(widget.delay, ...)`，`delay` 为 0 也是个 Timer，`dispose` 里只 `ignore()` 不 cancel。所以卸载树之前要**先** `pump(1ms)`（树还在，`_play` 不会打到已 dispose 的 controller）**再** `pumpWidget(SizedBox.shrink())`。
- **`kLongPressTimeout` 不在 `material.dart` 的 re-export 里**，要 `import 'package:flutter/gestures.dart'`。
- **进入编辑态的那一帧不要立刻 tap ✕。** ✕ 进场是 `scale 0→1` 弹簧且 `transformHitTests` 默认为 true，长按后只 `pump()` 一帧时 scale≈0，tap 必然打空。先 settle 再点。
- **入场错峰的 `.animate()` 包装层必须常驻，不能按 `editing` 切换。** 长按抬起磁贴的同一帧就进编辑态，若此时 `Positioned` 下的子 widget 从 `Animate` 变成 `LongPressDraggable`，`Widget.canUpdate` 不成立 → 旧 Element 整棵 deactivate → Draggable 的 State 被 dispose，而 Flutter 的 `_startDrag` 把 `onDragUpdate` / `onDragEnd` 都包在 `if (mounted)` 里（`drag_target.dart:522-528`），**拖拽被静默丢掉**，表现就是「拖了但顺序没变」，且 `_dragIndex` 永远清不掉、`_sync` 从此被挡死。flutter_animate 4.5.2 的 `_AnimateState.didUpdateWidget`（`animate.dart:294-306`）只在 `controller` / `_duration` 变化时重播、`delay` 变不重播，所以常驻不会导致重排时又淡入一遍。
- **`DraggableDetails.offset` 是全局坐标**（`drag_target.dart:589-591`），而布局函数算出的 `Rect` 是网格局部坐标。当落位起点用之前必须 `globalToLocal`，否则真机上磁贴会从屏幕左上方飞过来（测试里网格恰在 (0,0) 会掩盖这个 bug）。现在实际挂的回调是 `onDraggableCanceled`（见下一条），它给的 `offset` 与 `DraggableDetails.offset` 是同一个 `_lastOffset`（`drag_target.dart:981`），同样要转。
- **拖拽结束要挂 `onDraggableCanceled` 而不是 `onDragEnd`。** `onDragEnd` 带 mounted 守卫（`drag_target.dart:536`），拖拽期间 draggable 被卸载（例如拖到一半另一根手指切猫，`tilesProvider` 进 `AsyncLoading`、loading 分支把整个 `Stack` 换掉）就永远不回调，于是 `_dragIndex` 恒非 null、`_sync` 永久被挡死，页面卡在上一只猫的磁贴上。`onDraggableCanceled`（`:544-546`）**不带** mounted 守卫；本项目没有任何 `DragTarget`，`wasAccepted` 恒 false，所以它必定回调一次。配套在方法体开头加 `if (!mounted) return;`。
- **`Matrix4.getMaxScaleOnAxis()` 是个假绿陷阱**：它取三根轴里最长的那根，而 `Transform.scale` 只缩 x/y、z 恒为 1，所以 `Transform.scale(0)` 用它读出来仍是 1。要断言「缩到看不见了」得自己算 x 轴基向量长度。
- **断言 draggable 是否已卸载，不能用 `find.byType(TileCard)`**：拖拽 feedback 本身就是一块 `TileCard`，住在 Overlay 里、不随网格卸载。要断言 `find.byType(LongPressDraggable<String>)`。
- **扩命中区光包 `SizedBox` 没用**：`GestureDetector` 默认 `deferToChild`，透明区域不算命中，必须同时给 `behavior: HitTestBehavior.opaque`。
- 本阶段不做：磁贴新增（抽屉已负责）、跨猫拖拽、磁贴分组、删除的 Undo、设置页「减弱动画」开关、抽屉的两项动画补齐。

---

## 文件与职责映射

### 新增文件

- `lib/features/home/widgets/tile_layout.dart`：`TileSlot` / `TileLayout` / `layoutTiles` / `insertionIndexFor` / `knownTiles`，纯函数，无 widget 依赖。
- `lib/features/home/tile_edit_mode.dart`：`tileEditModeProvider` 与 `TileEditMode`。
- `lib/features/home/widgets/slot_transition.dart`：`rect` 变化时用弹簧补间的定位 widget。
- `lib/features/home/widgets/tile_card.dart`：单块磁贴的外观、抖动、✕、双击。
- `lib/features/home/widgets/edit_mode_bar.dart`：顶部编辑条。
- `test/features/tile_layout_test.dart`、`test/features/tile_edit_mode_provider_test.dart`、`test/features/slot_transition_test.dart`、`test/features/tile_card_test.dart`、`test/features/tile_edit_mode_test.dart`。

### 修改文件

- `lib/core/theme/shapes.dart`：新增 `AppShapes.lifted`（拖拽抬起时的加深阴影）。
- `lib/core/widgets/wheel_picker.dart`：改成 `ConsumerStatefulWidget`，`haptics` 为 null 时从 `hapticsProvider` 取——补里程碑 3 的遗漏，见 Task 3。
- `lib/data/providers.dart`：接收从 `record_form_controller.dart` 迁来的 `hapticsProvider`。
- `lib/data/services/record_form_controller.dart`：移除 `hapticsProvider` 的声明，改为 re-export 或直接删掉并让调用方从 `providers.dart` 取。
- `lib/features/home/widgets/tile_grid.dart`：`Wrap` → `Stack`；`ConsumerWidget` → `ConsumerStatefulWidget`，持 `_order` / `_dragIndex` / `_removing` / 抖动 controller；私有 `_TileCard` 移出到 `tile_card.dart`。
- `lib/features/home/home_page.dart`：挂顶部编辑条、全屏退出层、`PopScope`。
- `lib/features/drawer/category_drawer.dart`：编辑态时淡出 + `IgnorePointer`。
- `test/features/home_page_test.dart`：补「非编辑态单击磁贴仍即时打开弹窗」的回归。

---

## Task 1: 布局纯函数与未知类型过滤

**Files:**

- Create: `lib/features/home/widgets/tile_layout.dart`
- Create: `test/features/tile_layout_test.dart`

**Interfaces:**

```dart
const double kTileHeight = 112;
const double kTileGap = 12;

class TileSlot {
  const TileSlot({required this.tile, required this.rect});
  final Tile tile;
  final Rect rect;
}

class TileLayout {
  const TileLayout({required this.slots, required this.height});
  final List<TileSlot> slots;
  final double height;
  static const TileLayout empty = TileLayout(slots: <TileSlot>[], height: 0);
}

List<Tile> knownTiles(List<Tile> tiles);

TileLayout layoutTiles({
  required List<Tile> tiles,
  required double width,
  double gap = kTileGap,
  double tileHeight = kTileHeight,
});

int insertionIndexFor({required TileLayout layout, required Offset localPosition});
```

- [ ] **Step 1: 写会失败的测试**

创建 `test/features/tile_layout_test.dart`。宽度取 320 是因为 `(320 - 12) / 2 = 154` 正好整除，断言里不出现循环小数。

```dart
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/features/home/widgets/tile_layout.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// 只填布局关心的字段，时间戳给固定值。
Tile tile(String recordType, TileSize size, {int sortOrder = 0}) => Tile(
      id: 'tile-$recordType',
      catId: 'cat-1',
      recordType: recordType,
      size: size,
      sortOrder: sortOrder,
      createdAt: 0,
      updatedAt: 0,
    );

void main() {
  const double width = 320;

  group('layoutTiles', () {
    test('空列表高度为 0', () {
      final TileLayout layout = layoutTiles(tiles: <Tile>[], width: width);
      expect(layout.slots, isEmpty);
      expect(layout.height, 0);
    });

    test('4 块 small 排成 2 行 2 列', () {
      final TileLayout layout = layoutTiles(
        tiles: <Tile>[
          tile('weight', TileSize.small),
          tile('bath', TileSize.small),
          tile('vaccine', TileSize.small),
          tile('checkup', TileSize.small),
        ],
        width: width,
      );

      expect(layout.slots[0].rect, const Rect.fromLTWH(0, 0, 154, 112));
      expect(layout.slots[1].rect, const Rect.fromLTWH(166, 0, 154, 112));
      expect(layout.slots[2].rect, const Rect.fromLTWH(0, 124, 154, 112));
      expect(layout.slots[3].rect, const Rect.fromLTWH(166, 124, 154, 112));
      expect(layout.height, 236); // 2 * 112 + 12
    });
```

```dart
    test('wide 落在右列时换行，前一行留下空位', () {
      final TileLayout layout = layoutTiles(
        tiles: <Tile>[
          tile('bath', TileSize.small),
          tile('weight', TileSize.wide),
        ],
        width: width,
      );

      expect(layout.slots[0].rect, const Rect.fromLTWH(0, 0, 154, 112));
      // wide 没有挤到 (166, 0)，而是换到第二行占满——第一行右半格空着。
      expect(layout.slots[1].rect, const Rect.fromLTWH(0, 124, 320, 112));
      expect(layout.height, 236);
    });

    test('8 格混排最多 5 行', () {
      final TileLayout layout = layoutTiles(
        tiles: <Tile>[
          tile('weight', TileSize.wide),
          tile('bath', TileSize.small),
          tile('temperature', TileSize.wide),
          tile('vaccine', TileSize.small),
          tile('checkup', TileSize.small),
          tile('brushing', TileSize.small),
        ],
        width: width,
      );

      expect(
        layout.slots.map((TileSlot s) => s.rect.top).toList(),
        <double>[0, 124, 248, 372, 372, 496],
      );
      expect(layout.height, 608); // 5 * 112 + 4 * 12
    });

    test('宽度为 0 时不产出 slot，防止 LayoutBuilder 首帧算出负宽', () {
      final TileLayout layout = layoutTiles(
        tiles: <Tile>[tile('bath', TileSize.small)],
        width: 0,
      );
      expect(layout.slots, isEmpty);
    });
  });
```

```dart
  group('knownTiles', () {
    test('本版本不认识的 recordType 被过滤，不占 slot', () {
      final List<Tile> filtered = knownTiles(<Tile>[
        tile('weight', TileSize.small),
        tile('teleportation', TileSize.small), // 更高版本写下的类型
        tile('bath', TileSize.small),
      ]);

      expect(
        filtered.map((Tile t) => t.recordType).toList(),
        <String>['weight', 'bath'],
      );

      final TileLayout layout = layoutTiles(tiles: filtered, width: width);
      expect(layout.slots, hasLength(2));
      expect(layout.height, 112); // 两块并排一行，没有幽灵格子
    });
  });

  group('insertionIndexFor', () {
    // slot0 = wide (0,0,320,112)，中心 (160,56)
    // slot1 = small (0,124,154,112)，中心 (77,180)
    final TileLayout layout = layoutTiles(
      tiles: <Tile>[
        tile('weight', TileSize.wide),
        tile('bath', TileSize.small),
      ],
      width: width,
    );

    test('指针落在某块中心时返回该块索引', () {
      expect(insertionIndexFor(layout: layout, localPosition: const Offset(160, 56)), 0);
      expect(insertionIndexFor(layout: layout, localPosition: const Offset(77, 180)), 1);
    });

    test('指针落在空位里仍返回一个合法索引，不返回 -1', () {
      // (243, 230) 落在第二行右半格——那里没有磁贴。
      expect(insertionIndexFor(layout: layout, localPosition: const Offset(243, 230)), 1);
    });

    test('指针落在网格下方返回最后一块的索引', () {
      expect(insertionIndexFor(layout: layout, localPosition: const Offset(160, 900)), 1);
    });

    test('空布局返回 0', () {
      expect(insertionIndexFor(layout: TileLayout.empty, localPosition: Offset.zero), 0);
    });
  });
}
```

- [ ] **Step 2: 运行测试，确认失败原因是「文件不存在」而不是别的**

Run: `flutter test test/features/tile_layout_test.dart`

Expected: FAIL —— `Error: Couldn't resolve the package 'cat_app/features/home/widgets/tile_layout.dart'`，因为 `tile_layout.dart` 还没有。

- [ ] **Step 3: 写最小实现**

创建 `lib/features/home/widgets/tile_layout.dart`：

```dart
import 'package:flutter/widgets.dart';

import '../../../data/db/database.dart';
import '../../../data/models/enums.dart';
import '../../../data/models/record_type.dart';

/// 磁贴高度与间距。TileGrid 与布局函数共用同一组常量。
const double kTileHeight = 112;
const double kTileGap = 12;

/// 一块磁贴在网格中的位置。
class TileSlot {
  const TileSlot({required this.tile, required this.rect});

  final Tile tile;
  final Rect rect;
}

/// [layoutTiles] 的结果：每块磁贴的矩形，以及网格总高度。
class TileLayout {
  const TileLayout({required this.slots, required this.height});

  final List<TileSlot> slots;

  /// 供 Stack 外层的 SizedBox 用。Stack 自己不会撑开高度。
  final double height;

  static const TileLayout empty = TileLayout(slots: <TileSlot>[], height: 0);
}

/// 过滤掉本版本不认识的 recordType。
///
/// 必须在喂给 [layoutTiles] 之前调用：否则这些行会分到 slot，
/// 页面上多出一个点不动的幽灵格子。过滤后 `_order`、`slots`、
/// [insertionIndexFor] 的返回值共用同一套下标，不需要做映射。
List<Tile> knownTiles(List<Tile> tiles) => tiles
    .where((Tile t) => RecordType.fromStorageKey(t.recordType) != null)
    .toList(growable: false);
```

同一文件继续：

```dart
/// 把按 sortOrder 排好的磁贴列表映射成矩形。
///
/// 2 列贪心：wide 占满一行，右列放不下就换行，留下的半行空位**就空着**——
/// 所见即 sortOrder，不把后面的 small 提上来填洞。
TileLayout layoutTiles({
  required List<Tile> tiles,
  required double width,
  double gap = kTileGap,
  double tileHeight = kTileHeight,
}) {
  if (tiles.isEmpty || width <= 0) return TileLayout.empty;

  final double smallWidth = (width - gap) / 2;
  final List<TileSlot> slots = <TileSlot>[];

  int row = 0;
  int col = 0; // 0 = 左列，1 = 右列

  for (final Tile tile in tiles) {
    if (tile.size == TileSize.wide) {
      if (col != 0) {
        row++; // 这一步正是空位的来源：前一行右半格被放弃
        col = 0;
      }
      slots.add(TileSlot(
        tile: tile,
        rect: Rect.fromLTWH(0, row * (tileHeight + gap), width, tileHeight),
      ));
      row++;
    } else {
      slots.add(TileSlot(
        tile: tile,
        rect: Rect.fromLTWH(
          col * (smallWidth + gap),
          row * (tileHeight + gap),
          smallWidth,
          tileHeight,
        ),
      ));
      if (col == 0) {
        col = 1;
      } else {
        row++;
        col = 0;
      }
    }
  }

  // 循环结束时 row 指向下一个待用行；col == 0 说明最后一行已经用满并换过行了。
  final int lastRow = col == 0 ? row - 1 : row;
  return TileLayout(
    slots: slots,
    height: (lastRow + 1) * tileHeight + lastRow * gap,
  );
}
```

同一文件继续：

```dart
/// 指针位置对应的插入索引：中心点离指针最近的那个 slot。
///
/// 取最近中心而不是「指针落在哪个矩形里」：混排会留空位、块之间还有
/// 间隙，矩形命中会有死区，指针飘进洞里就没有答案。最近中心永远给得出
/// 一个答案；又因为每次搬动后布局立即重算，它是收敛稳定的。
int insertionIndexFor({
  required TileLayout layout,
  required Offset localPosition,
}) {
  if (layout.slots.isEmpty) return 0;

  int best = 0;
  double bestDistance = double.infinity;

  for (final (int i, TileSlot slot) in layout.slots.indexed) {
    final double distance = (slot.rect.center - localPosition).distanceSquared;
    if (distance < bestDistance) {
      bestDistance = distance;
      best = i;
    }
  }
  return best;
}
```

- [ ] **Step 4: 运行测试与静态分析**

Run: `flutter test test/features/tile_layout_test.dart`

Expected: PASS，10 个测试全绿。

Run: `flutter analyze`

Expected: `No issues found!`

- [ ] **Step 5: 提交**

```bash
git add lib/features/home/widgets/tile_layout.dart test/features/tile_layout_test.dart
git commit -m "feat: add tile grid layout function"
```

---

## Task 2: 编辑态 provider

**Files:**

- Create: `lib/features/home/tile_edit_mode.dart`
- Create: `test/features/tile_edit_mode_provider_test.dart`

- [ ] **Step 1: 写会失败的测试**

创建 `test/features/tile_edit_mode_provider_test.dart`：

```dart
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
```

- [ ] **Step 2: 运行测试确认失败**

Run: `flutter test test/features/tile_edit_mode_provider_test.dart`

Expected: FAIL —— 找不到 `cat_app/features/home/tile_edit_mode.dart`。

- [ ] **Step 3: 写最小实现**

创建 `lib/features/home/tile_edit_mode.dart`：

```dart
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
    // `StateT?` 与 `String?` 撞在一起而失败（analyzer 报 could_not_infer，
    // error 级；CFE 比 analyzer 宽松，光跑测试发现不了）。
    ref.listen<String?>(selectedCatIdProvider, (String? _, String? _) {
      state = false;
    });
    return false;
  }

  void enter() => state = true;

  void exit() => state = false;
}
```

- [ ] **Step 4: 运行测试与静态分析**

Run: `flutter test test/features/tile_edit_mode_provider_test.dart`

Expected: PASS，3 个测试全绿。

Run: `flutter analyze`

Expected: `No issues found!`

- [ ] **Step 5: 提交**

```bash
git add lib/features/home/tile_edit_mode.dart test/features/tile_edit_mode_provider_test.dart
git commit -m "feat: add tile edit mode provider"
```

---

## Task 3: hapticsProvider 归位并接通滚筒触觉

**为什么在这个里程碑里做：** 编辑态的拖拽换位需要注入式 `Haptics`。查现状发现 `hapticsProvider` 声明在 `record_form_controller.dart:78` 但**全项目无人消费**，而 `WheelPicker.haptics` 是可选参数、5 个调用点没有一个传值——上游规格 §4.4 把「每滚过一格触觉反馈」称为「手感的关键，成本极低」，实际是死代码。移动 provider 时顺手接通，改动只落在一个 widget 文件里。

**与规格 §7.2 的偏差：** 规格写的是把 `hapticsProvider` 挪到 `lib/data/providers.dart`。实际改挪到 `lib/core/utils/haptics.dart`——接口、实现、provider 放在一处，且避免 `core/widgets/wheel_picker.dart` 反向依赖 `data/`。

**Files:**

- Modify: `lib/core/utils/haptics.dart`
- Modify: `lib/core/widgets/wheel_picker.dart`
- Modify: `lib/data/services/record_form_controller.dart:78`
- Create: `test/core/wheel_picker_haptics_test.dart`

- [ ] **Step 1: 写会失败的测试**

创建 `test/core/wheel_picker_haptics_test.dart`：

```dart
import 'package:cat_app/core/utils/haptics.dart';
import 'package:cat_app/core/widgets/wheel_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeHaptics implements Haptics {
  int clicks = 0;

  @override
  Future<void> selectionClick() async => clicks++;
}

void main() {
  testWidgets('没有显式传 haptics 时，滚筒从 hapticsProvider 取并每格触发一次',
      (WidgetTester tester) async {
    final FakeHaptics haptics = FakeHaptics();
    int selected = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [hapticsProvider.overrideWithValue(haptics)],
        child: MaterialApp(
          home: Scaffold(
            body: WheelPicker(
              values: const <String>['0', '1', '2', '3', '4'],
              value: 0,
              label: '测试',
              onChanged: (int index) => selected = index,
            ),
          ),
        ),
      ),
    );

    await tester.drag(find.byType(WheelPicker), const Offset(0, -42));
    await tester.pumpAndSettle();

    expect(selected, isNot(0), reason: '滚筒确实滚动了一格');
    expect(haptics.clicks, greaterThan(0), reason: '每滚过一格要有触觉反馈');
  });
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `flutter test test/core/wheel_picker_haptics_test.dart`

Expected: FAIL —— `Undefined name 'hapticsProvider'`，因为它此刻还在 `record_form_controller.dart` 里。

- [ ] **Step 3: 把 provider 挪到 core 并接通滚筒**

`lib/core/utils/haptics.dart` 全文替换为：

```dart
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
```

`lib/data/services/record_form_controller.dart` 删除第 78 行的旧声明：

```dart
// 删掉这一行，改由 core/utils/haptics.dart 提供
final hapticsProvider = Provider<Haptics>((Ref ref) => const SystemHaptics());
```

`lib/core/widgets/wheel_picker.dart` 改三处——加 import、换基类、取 provider：

```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cat_app/core/utils/haptics.dart';

class WheelPicker extends ConsumerStatefulWidget {
  // 构造函数与字段不变
  @override
  ConsumerState<WheelPicker> createState() => _WheelPickerState();
}

class _WheelPickerState extends ConsumerState<WheelPicker> {
  // 其余不变，只改 onSelectedItemChanged 里的那一行：
  //   widget.haptics?.selectionClick();
  // 改成带声明类型的局部变量，再调用：
  //   final Haptics haptics = widget.haptics ?? ref.read(hapticsProvider);
  //   haptics.selectionClick();
}
```

**不要写成一行 `(widget.haptics ?? ref.read(hapticsProvider)).selectionClick();`——编译不过。** `??` 的右操作数在没有下推上下文时会拿左操作数的 `Haptics?` 当上下文类型，`ref.read` 的 `StateT` 于是被推成 `Haptics?`，整个表达式类型成了 `Haptics?`，报 `Method 'selectionClick' cannot be called on 'Haptics?' because it is potentially null`。声明局部变量给出了 `Haptics` 这个下推上下文，推断才正确。（Task 7 里的 `ref.read(hapticsProvider).selectionClick()` 没有 `??`，不受影响。）

删掉 `record_form_controller.dart` 里那行声明后，该文件的 `import '../../core/utils/haptics.dart';` 会变成 unused（文件内已无 `Haptics` / `SystemHaptics` 引用），一并删掉，否则 analyze 报 `unused_import`。

显式的 `haptics` 参数保留：直接构造 `WheelPicker` 的既有 widget 测试不必套 `ProviderScope`。

- [ ] **Step 4: 运行全量测试**

`WheelPicker` 换了基类，既有的表单与弹窗测试都会碰到它，必须跑全量而不只是新测试。

Run: `flutter test`

Expected: 全绿。若 `test/features/record_forms_test.dart` 或 `record_sheet_test.dart` 因为 `WheelPicker` 现在需要 `ProviderScope` 而报 `No ProviderScope found`，给对应的 pump 加上 `ProviderScope(child: ...)` 外层，不要改回 `StatefulWidget`。

Run: `flutter analyze`

Expected: `No issues found!`

- [ ] **Step 5: 提交**

```bash
git add lib/core/utils/haptics.dart lib/core/widgets/wheel_picker.dart \
  lib/data/services/record_form_controller.dart test/core/wheel_picker_haptics_test.dart
git commit -m "fix: wire wheel picker haptics through provider"
```

---

## Task 4: SlotTransition 弹簧位移

**Files:**

- Create: `lib/features/home/widgets/slot_transition.dart`
- Create: `test/features/slot_transition_test.dart`
- Modify: `lib/core/theme/shapes.dart`

**Interfaces:**

```dart
class SlotTransition extends StatefulWidget {
  const SlotTransition({
    required this.rect,
    required this.child,
    this.from,
    this.reduceMotion = false,
    super.key,
  });

  final Rect rect;

  /// 松手落位时的起点。给了就从这里弹回 [rect]，避免 feedback
  /// 原地消失、真磁贴在别处闪现的接缝。
  final Rect? from;

  final bool reduceMotion;
  final Widget child;
}
```

- [ ] **Step 1: 写会失败的测试**

创建 `test/features/slot_transition_test.dart`：

```dart
import 'package:cat_app/features/home/widgets/slot_transition.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 取出被 SlotTransition 定位的子节点当前的实际矩形。
Rect childRect(WidgetTester tester) => tester.getRect(find.byKey(const ValueKey<String>('child')));

Widget harness(Rect rect, {Rect? from, bool reduceMotion = false}) => MaterialApp(
      home: Stack(
        children: <Widget>[
          SlotTransition(
            rect: rect,
            from: from,
            reduceMotion: reduceMotion,
            child: const ColoredBox(
              key: ValueKey<String>('child'),
              color: Color(0xFF000000),
            ),
          ),
        ],
      ),
    );

void main() {
  testWidgets('首帧直接吸附到目标位置，不播入场动画', (WidgetTester tester) async {
    await tester.pumpWidget(harness(const Rect.fromLTWH(10, 20, 100, 50)));
    expect(childRect(tester), const Rect.fromLTWH(10, 20, 100, 50));
  });

  testWidgets('rect 变化时补间过去，中途位置既不是起点也不是终点',
      (WidgetTester tester) async {
    await tester.pumpWidget(harness(const Rect.fromLTWH(0, 0, 100, 50)));
    await tester.pumpWidget(harness(const Rect.fromLTWH(0, 200, 100, 50)));

    await tester.pump(const Duration(milliseconds: 60));
    final double midway = childRect(tester).top;
    expect(midway, greaterThan(0));
    expect(midway, lessThan(200));

    await tester.pumpAndSettle();
    expect(childRect(tester), const Rect.fromLTWH(0, 200, 100, 50));
  });
```

同一文件继续：

```dart
  testWidgets('from 给定时从该位置弹回目标位置', (WidgetTester tester) async {
    await tester.pumpWidget(harness(
      const Rect.fromLTWH(0, 0, 100, 50),
      from: const Rect.fromLTWH(150, 300, 100, 50),
    ));

    // 首帧就在 from 上，之后才弹向 rect。
    expect(childRect(tester).left, 150);

    await tester.pumpAndSettle();
    expect(childRect(tester), const Rect.fromLTWH(0, 0, 100, 50));
  });

  testWidgets('reduceMotion 为真时一帧到位', (WidgetTester tester) async {
    await tester.pumpWidget(harness(
      const Rect.fromLTWH(0, 0, 100, 50),
      reduceMotion: true,
    ));
    await tester.pumpWidget(harness(
      const Rect.fromLTWH(0, 200, 100, 50),
      reduceMotion: true,
    ));

    await tester.pump(AppDurations.micro);
    expect(childRect(tester).top, 200);
  });
}
```

测试文件顶部补一行 import：`import 'package:cat_app/core/theme/motion.dart';`

- [ ] **Step 2: 运行测试确认失败**

Run: `flutter test test/features/slot_transition_test.dart`

Expected: FAIL —— 找不到 `cat_app/features/home/widgets/slot_transition.dart`。

- [ ] **Step 3: 写最小实现**

创建 `lib/features/home/widgets/slot_transition.dart`：

```dart
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../core/theme/motion.dart';

/// 把子节点定位到 [rect]，并在 [rect] 变化时用弹簧补间过去。
///
/// 不用 `AnimatedPositioned`：它只吃 `Curve`，而规格把 `spring` 明确
/// 指给了「磁贴落位」。这里用一个 0→1 的 unbounded controller 配
/// [SpringSimulation]，再 `Rect.lerp`——欠阻尼会让 value 过冲到 1.02
/// 左右，`Rect.lerp` 在 t > 1 时正常外插，果冻感就出来了。
class SlotTransition extends StatefulWidget {
  const SlotTransition({
    required this.rect,
    required this.child,
    this.from,
    this.reduceMotion = false,
    super.key,
  });

  final Rect rect;
  final Rect? from;
  final bool reduceMotion;
  final Widget child;

  @override
  State<SlotTransition> createState() => _SlotTransitionState();
}

class _SlotTransitionState extends State<SlotTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spring =
      AnimationController.unbounded(vsync: this, value: 1);

  late Rect _from;
  late Rect _to;

  /// 此刻真正占据的矩形。
  ///
  /// 停下后直接返回 [_to] 而不是继续插值：[SpringSimulation.isDone] 留了
  /// 1e-3 的收敛容差，插值结果会永远差零点几个像素，而落位必须是准的。
  /// `isAnimating` 在最后一 tick 就已经是 false——`AnimationController._tick`
  /// 里 `stop()` 排在 `notifyListeners()` 之前，所以不多花一帧。
  Rect get _current =>
      _spring.isAnimating ? Rect.lerp(_from, _to, _spring.value)! : _to;

  @override
  void initState() {
    super.initState();
    _to = widget.rect;
    _from = widget.from ?? widget.rect;
    // 首帧：给了 from 就从 from 弹向 rect，否则直接吸附、不播入场动画。
    if (widget.from != null) _run();
  }
```

同一文件继续：

```dart
  @override
  void didUpdateWidget(covariant SlotTransition old) {
    super.didUpdateWidget(old);
    if (old.rect == widget.rect && old.from == widget.from) return;

    // 起点取「当前实际位置」而不是旧的目标位置：连续换位时不会回跳。
    // 不要 clamp 到 [0,1]——过冲阶段（value ≈ 1.02）clamp 会把起点算成
    // 目标位置，而磁贴其实已经越过去了，接着走就会看到一次回跳。
    // from 这一帧才给出时以它为准；从有变无也走 _current。
    final Rect? handoff = widget.from != old.from ? widget.from : null;
    _from = handoff ?? _current;
    _to = widget.rect;
    _run();
  }

  void _run() {
    _spring.value = 0;
    if (widget.reduceMotion) {
      // 短促、无过冲。不用 Curves.linear 是为了守住「全 App 只用
      // AppCurves 四条曲线」这条纪律。
      _spring.animateTo(1, duration: AppDurations.micro, curve: AppCurves.smooth);
      return;
    }
    _spring.animateWith(SpringSimulation(AppCurves.spring, 0, 1, 0));
  }

  @override
  void dispose() {
    _spring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _spring,
      builder: (BuildContext context, Widget? child) => Positioned.fromRect(
        rect: _current,
        child: child!,
      ),
      child: widget.child,
    );
  }
}
```

`reduceMotion` 用 `AppDurations.micro` + `AppCurves.smooth` 的短补间而不是弹簧：去掉过冲，但保留「位置在变」的连续感，测试断言的是「micro 之后就在终点」。

- [ ] **Step 4: 加 AppShapes.lifted**

`lib/core/theme/shapes.dart` 在 `pressed` 之后追加：

```dart
  /// 拖拽抬起时加深的阴影，配合 scale 1.05 制造「拿起来」的错觉。
  static List<BoxShadow> lifted(CreamPalette palette) => <BoxShadow>[
        BoxShadow(
          color: palette.shadowNear,
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
        BoxShadow(
          color: palette.shadowFar,
          blurRadius: 40,
          offset: const Offset(0, 16),
        ),
      ];
```

- [ ] **Step 5: 运行测试与静态分析**

Run: `flutter test test/features/slot_transition_test.dart`

Expected: PASS，4 个测试全绿。

Run: `flutter analyze`

Expected: `No issues found!`

- [ ] **Step 6: 提交**

```bash
git add lib/features/home/widgets/slot_transition.dart lib/core/theme/shapes.dart \
  test/features/slot_transition_test.dart
git commit -m "feat: add spring slot transition"
```

---

## Task 5: TileCard —— 抖动、✕、双击

把 `tile_grid.dart` 里的私有 `_TileCard` 提成独立文件并加上编辑态的三件事。抖动的 controller 由父级持有、以 `Animation<double>` 传入，相位与 `RepaintBoundary` 在本 widget 内。

**Files:**

- Create: `lib/features/home/widgets/tile_card.dart`
- Create: `test/features/tile_card_test.dart`

**Interfaces:**

```dart
class TileCard extends ConsumerStatefulWidget {
  const TileCard({
    required this.tile,
    required this.accent,
    required this.editing,
    required this.jiggle,
    this.onOpenRecord,
    this.onRemove,
    this.onToggleSize,
    this.reduceMotion = false,
    super.key,
  });

  final Tile tile;
  final Color accent;
  final bool editing;

  /// 父级单个 controller 驱动全部磁贴的抖动，避免每块一个 controller。
  final Animation<double> jiggle;

  final TileRecordOpener? onOpenRecord;

  /// 离场动画播完后才回调，由父级去落库。
  final VoidCallback? onRemove;

  final VoidCallback? onToggleSize;
  final bool reduceMotion;
}

/// 抖动相位：取自 id 而非 Random，对同一块磁贴稳定、块之间互不同相。
double jigglePhaseFor(String tileId);
```

- [ ] **Step 1: 写会失败的测试**

创建 `test/features/tile_card_test.dart`：

```dart
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/features/home/widgets/tile_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Tile makeTile(String recordType, {TileSize size = TileSize.small}) => Tile(
      id: 'tile-$recordType',
      catId: 'cat-1',
      recordType: recordType,
      size: size,
      sortOrder: 0,
      createdAt: 0,
      updatedAt: 0,
    );
```

同一文件继续：

```dart
class _Harness extends StatefulWidget {
  const _Harness({required this.builder});
  final Widget Function(Animation<double> jiggle) builder;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> with SingleTickerProviderStateMixin {
  late final AnimationController c =
      AnimationController(vsync: this, duration: const Duration(seconds: 1))
        ..value = 0.25; // 固定相位，测试不依赖时间推进

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(width: 160, height: 112, child: widget.builder(c)),
          ),
        ),
      );
}

/// 抖动那一层的标记。断言「有没有在抖」比去读 Matrix4 稳：
/// 某个相位上正弦值恰好为 0 时读矩阵会误判成「没抖」。
const Key kJiggleKey = ValueKey<String>('tile-jiggle');
```

抖动层带一个固定 Key，测试据此判断分支走没走，不去读 `Matrix4`——正弦在某些相位恰好为 0，读矩阵会把「正在抖但此刻角度为 0」误判成「没抖」。


同一文件继续：

```dart
void main() {
  testWidgets('非编辑态不显示 ✕、不抖动', (WidgetTester tester) async {
    await tester.pumpWidget(_Harness(
      builder: (Animation<double> j) => TileCard(
        tile: makeTile('bath'),
        accent: const Color(0xFFE8A87C),
        editing: false,
        jiggle: j,
      ),
    ));
    await tester.pump();

    expect(find.byIcon(Icons.close), findsNothing);
    expect(find.byKey(kJiggleKey), findsNothing);
  });

  testWidgets('编辑态显示 ✕ 并在抖动', (WidgetTester tester) async {
    await tester.pumpWidget(_Harness(
      builder: (Animation<double> j) => TileCard(
        tile: makeTile('bath'),
        accent: const Color(0xFFE8A87C),
        editing: true,
        jiggle: j,
        onRemove: () {},
      ),
    ));
    await tester.pump();

    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(find.byKey(kJiggleKey), findsOneWidget);
  });

  testWidgets('reduceMotion 为真时编辑态也不抖动', (WidgetTester tester) async {
    await tester.pumpWidget(_Harness(
      builder: (Animation<double> j) => TileCard(
        tile: makeTile('bath'),
        accent: const Color(0xFFE8A87C),
        editing: true,
        jiggle: j,
        reduceMotion: true,
        onRemove: () {},
      ),
    ));
    await tester.pump();

    expect(find.byKey(kJiggleKey), findsNothing);
  });
```

同一文件继续：

```dart
  testWidgets('点 ✕ 先播离场动画，动画结束后才回调 onRemove', (WidgetTester tester) async {
    bool removed = false;
    await tester.pumpWidget(_Harness(
      builder: (Animation<double> j) => TileCard(
        tile: makeTile('bath'),
        accent: const Color(0xFFE8A87C),
        editing: true,
        jiggle: j,
        onRemove: () => removed = true,
      ),
    ));
    await tester.pump();

    await tester.tap(find.byIcon(Icons.close));
    await tester.pump(const Duration(milliseconds: 60));
    expect(removed, isFalse, reason: '先落库会让磁贴从树上消失，离场动画没机会播');

    await tester.pumpAndSettle();
    expect(removed, isTrue);
  });

  testWidgets('编辑态双击触发换尺寸，单击不打开记录弹窗', (WidgetTester tester) async {
    bool toggled = false;
    bool opened = false;

    await tester.pumpWidget(_Harness(
      builder: (Animation<double> j) => TileCard(
        tile: makeTile('bath'),
        accent: const Color(0xFFE8A87C),
        editing: true,
        jiggle: j,
        onToggleSize: () => toggled = true,
        onOpenRecord: ({required String catId, required RecordType type, required Rect sourceRect}) =>
            opened = true,
      ),
    ));
    await tester.pump();

    await tester.tap(find.byType(TileCard));
    await tester.pump(const Duration(milliseconds: 400));
    expect(opened, isFalse, reason: '编辑态里单击磁贴什么也不做');

    await tester.tap(find.byType(TileCard));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byType(TileCard));
    await tester.pumpAndSettle();
    expect(toggled, isTrue);
  });
}
```

测试文件顶部补一行 import：`import 'package:cat_app/data/models/record_type.dart';`

- [ ] **Step 2: 运行测试确认失败**

Run: `flutter test test/features/tile_card_test.dart`

Expected: FAIL —— 找不到 `cat_app/features/home/widgets/tile_card.dart`。

- [ ] **Step 3: 写实现**

创建 `lib/features/home/widgets/tile_card.dart`。第一部分——相位函数与外壳：

```dart
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/motion.dart';
import '../../../core/widgets/cream_card.dart';
import '../../../data/db/database.dart';
import '../../../data/models/enums.dart';
import '../../../data/models/record_type.dart';
import '../../../data/models/tile_state.dart';
import '../../../data/providers.dart';
import 'tile_content.dart';

typedef TileRecordOpener =
    void Function({
      required String catId,
      required RecordType type,
      required Rect sourceRect,
    });

/// 抖动幅度：±0.8°。
const double _kJiggleRadians = 0.8 * math.pi / 180;

/// 抖动相位。
///
/// 取自 id 而非 `Random()`：对同一块磁贴稳定（每次进编辑态一致、可被测试
/// 断言），块之间又互不同相。同相位会像机器，异相位才像活的。
double jigglePhaseFor(String tileId) => (tileId.hashCode % 1000) / 1000;
```

第二部分——给 `CreamCard` 加 `onDoubleTap`。`lib/core/widgets/cream_card.dart` 加一个字段并接到已有的 `GestureDetector` 上：

```dart
  const CreamCard({
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onDoubleTap,          // 新增
    this.padding = const EdgeInsets.all(16),
    this.color,
    super.key,
  });

  final VoidCallback? onDoubleTap;   // 新增

  // build 里的 GestureDetector 追加一行：
  //   onDoubleTap: widget.onDoubleTap,
```

放在同一个 `GestureDetector` 里而不是外面再套一层，是为了避免两个手势识别器进同一个竞技场互抢：单个 `GestureDetector` 内部会自行协调，双击窗口内单击延迟触发。编辑态里 `onTap` 传 `null`、非编辑态 `onDoubleTap` 传 `null`，所以那 300 ms 延迟在任一状态下都不可感知。

第三部分——`TileCard` 本体，接在 `tile_card.dart` 的相位函数之后：

```dart
class TileCard extends ConsumerStatefulWidget {
  const TileCard({
    required this.tile,
    required this.accent,
    required this.editing,
    required this.jiggle,
    this.onOpenRecord,
    this.onRemove,
    this.onToggleSize,
    this.reduceMotion = false,
    super.key,
  });

  final Tile tile;
  final Color accent;
  final bool editing;
  final Animation<double> jiggle;
  final TileRecordOpener? onOpenRecord;
  final VoidCallback? onRemove;
  final VoidCallback? onToggleSize;
  final bool reduceMotion;

  @override
  ConsumerState<TileCard> createState() => _TileCardState();
}
```

同一文件继续：

```dart
class _TileCardState extends ConsumerState<TileCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _exit =
      AnimationController(vsync: this, duration: AppDurations.normal);

  @override
  void dispose() {
    _exit.dispose();
    super.dispose();
  }

  /// 先播离场、后落库。
  ///
  /// 反过来的话 tilesProvider 会立刻推回新列表、磁贴直接从树上消失，
  /// 离场动画根本没有机会播。
  Future<void> _remove() async {
    await _exit.forward();
    if (!mounted) return;
    widget.onRemove?.call();
  }

  void _open(RecordType type) {
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    widget.onOpenRecord!(
      catId: widget.tile.catId,
      type: type,
      sourceRect: box.localToGlobal(Offset.zero) & box.size,
    );
  }

  @override
  Widget build(BuildContext context) {
    final RecordType? type = RecordType.fromStorageKey(widget.tile.recordType);
    // 数据库里存着本版本不认识的类型：静默跳过而不是崩掉整个首页。
    // 正常路径上 knownTiles 已经先过滤过了，这里是兜底。
    if (type == null) return const SizedBox.shrink();

    final TileState? state = ref.watch(
      tileStateProvider((catId: widget.tile.catId, type: type)),
    );

    Widget card = CreamCard(
      onTap: widget.editing || widget.onOpenRecord == null
          ? null
          : () => _open(type),
      onDoubleTap: widget.editing ? widget.onToggleSize : null,
      child: TileContent(
        type: type,
        state: state,
        accent: widget.accent,
        isWide: widget.tile.size == TileSize.wide,
      ),
    );
```

`build` 方法续：

```dart
    if (widget.editing && !widget.reduceMotion) {
      // RepaintBoundary 隔离循环动画，不牵连父级重绘——性能预算的硬要求。
      card = RepaintBoundary(
        key: kJiggleKey,
        child: AnimatedBuilder(
          animation: widget.jiggle,
          builder: (BuildContext context, Widget? child) => Transform.rotate(
            angle: _kJiggleRadians *
                math.sin(2 *
                    math.pi *
                    (widget.jiggle.value + jigglePhaseFor(widget.tile.id))),
            child: child,
          ),
          child: card,
        ),
      );
    }

    card = AnimatedBuilder(
      animation: _exit,
      builder: (BuildContext context, Widget? child) {
        if (_exit.value == 0) return child!;
        if (widget.reduceMotion) {
          return Opacity(opacity: 1 - _exit.value, child: child);
        }
        return Transform.rotate(
          angle: 0.4 * _exit.value,
          child: Transform.scale(scale: 1 - _exit.value, child: child),
        );
      },
      child: card,
    );

    return Stack(
      clipBehavior: Clip.none, // ✕ 探到磁贴外面，别被裁掉
      children: <Widget>[
        Positioned.fill(child: card),
        if (widget.editing)
          Positioned(
            top: -6,
            right: -6,
            child: _RemoveButton(
              onTap: _remove,
              reduceMotion: widget.reduceMotion,
            ),
          ),
      ],
    );
  }
}
```

把 `kJiggleKey` 的声明从测试文件搬到 `tile_card.dart` 里（测试 import 它，不要两处各写一份）。

第四部分——✕ 按钮，接在 `tile_card.dart` 末尾：

```dart
/// 编辑态右上角的移除按钮。进场是 scale 0→1 的弹簧。
class _RemoveButton extends StatefulWidget {
  const _RemoveButton({required this.onTap, required this.reduceMotion});

  final VoidCallback onTap;
  final bool reduceMotion;

  @override
  State<_RemoveButton> createState() => _RemoveButtonState();
}

class _RemoveButtonState extends State<_RemoveButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _in =
      AnimationController.unbounded(vsync: this, value: 0);

  @override
  void initState() {
    super.initState();
    if (widget.reduceMotion) {
      _in.value = 1;
    } else {
      _in.animateWith(SpringSimulation(AppCurves.spring, 0, 1, 0));
    }
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _in,
      builder: (BuildContext context, Widget? child) =>
          Transform.scale(scale: _in.value.clamp(0.0, 1.1), child: child),
      child: Semantics(
        label: '移除磁贴',
        button: true,
        child: GestureDetector(
          onTap: widget.onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              shape: BoxShape.circle,
              boxShadow: AppShapes.pressed(
                CreamPalette.of(Theme.of(context).brightness),
              ),
            ),
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.close, size: 14),
            ),
          ),
        ),
      ),
    );
  }
}
```

`tile_card.dart` 顶部补两行 import：`import 'package:flutter/physics.dart';` 与 `import '../../../core/theme/colors.dart';`、`import '../../../core/theme/shapes.dart';`

- [ ] **Step 4: 运行测试与静态分析**

Run: `flutter test test/features/tile_card_test.dart`

Expected: PASS，5 个测试全绿。

Run: `flutter analyze`

Expected: `No issues found!`

- [ ] **Step 5: 提交**

```bash
git add lib/features/home/widgets/tile_card.dart lib/core/widgets/cream_card.dart \
  test/features/tile_card_test.dart
git commit -m "feat: add tile card edit affordances"
```

---

## Task 6: 顶部编辑条

**Files:**

- Create: `lib/features/home/widgets/edit_mode_bar.dart`

本任务不单独建测试文件：编辑条的进出与「完成」按钮在 Task 8 的端到端测试里覆盖，单独为它写 widget 测试只会重复断言同一件事。

- [ ] **Step 1: 写实现**

创建 `lib/features/home/widgets/edit_mode_bar.dart`：

```dart
import 'package:flutter/material.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/motion.dart';
import '../../../core/theme/shapes.dart';

/// 编辑态顶部的胶囊条。
///
/// 浮在内容上方而不挤压布局——否则进入编辑态时整页会跳一下。
/// 「双击换尺寸」是无法自发现的手势，这行提示是它唯一的告知途径；
/// 「完成」则是 Windows/Web 预览下唯一确定的退出口（那里没有返回键）。
class EditModeBar extends StatelessWidget {
  const EditModeBar({required this.visible, required this.onDone, super.key});

  final bool visible;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);

    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : const Offset(0, -1.5),
        duration: AppDurations.normal,
        curve: AppCurves.emphasized,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: AppDurations.normal,
          // 必须显式给曲线：ImplicitlyAnimatedWidget 默认 Curves.linear
          // （implicit_animations.dart:288），不写就会和上面 AnimatedSlide 的
          // emphasized 不同步，也破了「全 App 只用四条 AppCurves」这条纪律。
          curve: AppCurves.emphasized,
          child: _bar(palette),
        ),
      ),
    );
  }
```

同一文件继续：

```dart
  Widget _bar(CreamPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: AppShapes.pill,
          boxShadow: AppShapes.soft(palette),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: <Widget>[
              TextButton(onPressed: onDone, child: const Text('完成')),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  '拖动排序 · 双击换尺寸',
                  style: TextStyle(fontSize: 13, color: palette.textSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
```

- [ ] **Step 2: 静态分析**

Run: `flutter analyze`

Expected: `No issues found!`

- [ ] **Step 3: 提交**

```bash
git add lib/features/home/widgets/edit_mode_bar.dart
git commit -m "feat: add edit mode bar"
```

---

## Task 7: TileGrid 拖拽状态机

整个里程碑的核心。`TileGrid` 从 `Wrap` + `ConsumerWidget` 改成 `Stack` + `ConsumerStatefulWidget`。

**Files:**

- Modify: `lib/features/home/widgets/tile_grid.dart`（全文替换）
- Create: `test/features/tile_edit_mode_test.dart`

测试直接挂 `TileGrid` 而不是整个 `CatApp`：拖拽与落库需要真实数据库和真实 provider 图，但不需要首页的其余部分。首页接线的验证留给 Task 8。

**本 task 必须顺手处理的三件事（前面几个 task 交接下来的）：**

1. **删掉 `tile_grid.dart` 里原有的 `TileRecordOpener` typedef。** Task 5 已把这个 typedef 放进 `tile_card.dart`，现在两处各有一份。本 task 是全文替换 `tile_grid.dart`，替换后必须只保留 `export 'tile_card.dart' show TileRecordOpener;`——否则 `tile_grid.dart` 同时声明并 re-export 同名类型，`home_page.dart` 的引用会歧义。

2. **删掉 `tile_grid.dart:38-39` 的私有常量 `_gap = 12` 与 `_height = 112`**，全部改用 `tile_layout.dart` 导出的 `kTileGap` / `kTileHeight`。现在这两组值是重复而非共用，以后改 gap 只改一处会静默失配、且编译期发现不了。
2. **把 ✕ 的命中区扩到至少 24×24。** 现在 `_RemoveButton` 视觉直径约 22px 且 `Positioned(top: -6, right: -6)` 有 6px 探到磁贴外面；`RenderBox.hitTest` 先做 `size.contains`，探出去那部分点不到，有效命中区只有约 16×16，低于 WCAG 2.2 的 24×24 最小目标尺寸——而删除是不可逆操作，点不准的代价是误删或反复戳。**做法：圆圈的视觉位置和尺寸不动**，在 `_RemoveButton` 外层包一个 32×32 的透明 `SizedBox` 并让圆圈居中，使落在磁贴内的有效区达到 26×26。在 `test/features/tile_card_test.dart` 补一条断言：`tester.getSize(find.byType(_RemoveButton) 的可命中祖先)` 不小于 24×24，或更直接地断言点击圆圈边缘 10px 处仍能触发 `onRemove`。

3. **`_order` 必须是可增删的 list。** `knownTiles` 返回 `toList(growable: false)`，直接在它上面 `insert` / `removeAt` 会在运行时抛 `UnsupportedError`，编译期发现不了。`_sync` 里必须再 `.toList()` 拷一份（计划给的代码已经这么写了，改的时候别把它简化掉）。

4. **给 ✕ 加防重入闸。** `_RemoveButton` 在 `Stack` 里是 `card` 的兄弟（`tile_card.dart:169-182`），不在 `_exit` 的 `AnimatedBuilder` 内，所以离场那 240ms 里它仍是原尺寸、仍可点；连点两次会拿到两个 `TickerFuture`、`onRemove` 触发两次。在 `_remove()` 开头加 `if (_exit.isAnimating || _exit.isCompleted) return;`，落库那侧也做成幂等。

5. **绝对不要给 ✕ 的 `Transform.scale` 加 `transformHitTests: false`。** 看似修「scale≈0 时点不到」，实际会让 `tile_card_test.dart` 第 4 条挂掉：✕ 进场是 `scale 0→1` 弹簧，`Transform.scale` 默认 `transformHitTests: true`，测试靠 `pumpCard` 先 pump 200ms 让 scale 接近 1 才 tap 得中。默认行为是那条测试成立的前提。（这也是为什么挂载必须 pump 约 200ms 而不是一帧——只 `pump()` 一次时 scale≈0，tap 会 miss。）

- [ ] **Step 1: 写会失败的测试**

创建 `test/features/tile_edit_mode_test.dart`：

```dart
import 'package:cat_app/core/utils/haptics.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/data/repositories/tile_repository.dart';
import 'package:cat_app/data/seed_service.dart';
import 'package:cat_app/features/home/tile_edit_mode.dart';
import 'package:cat_app/features/home/widgets/tile_card.dart';
import 'package:cat_app/features/home/widgets/tile_grid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

class FakeHaptics implements Haptics {
  int clicks = 0;

  @override
  Future<void> selectionClick() async => clicks++;
}

void main() {
  late AppDatabase db;
  late TileRepository tiles;
  late String catId;
  late ProviderContainer container;

  setUp(() async {
    db = createTestDatabase();
    await SeedService(CatRepository(db), RecordRepository(db)).seedIfEmpty();
    tiles = TileRepository(db);
    catId = (await CatRepository(db).watchAll().first).first.id;
  });

  tearDown(() async => db.close());

  /// 种子给每只猫 4 块磁贴：体重 wide + 体内驱虫/洗澡/疫苗 small，共 5 格。
  Future<void> pumpGrid(
    WidgetTester tester, {
    Haptics? haptics,
  }) async {
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        if (haptics != null) hapticsProvider.overrideWithValue(haptics),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: TileGrid(catId: catId, accent: const Color(0xFFE8A87C)),
            ),
          ),
        ),
      ),
    );
    for (int i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
```

同一文件继续：

```dart
  Future<List<String>> orderedTypes() async {
    final List<Tile> list = await tiles.watchForCat(catId).first;
    return list.map((Tile t) => t.recordType).toList();
  }

  testWidgets('长按磁贴进入编辑态', (WidgetTester tester) async {
    await pumpGrid(tester);
    expect(container.read(tileEditModeProvider), isFalse);

    await tester.longPress(find.byType(TileCard).first);
    await tester.pump();

    expect(container.read(tileEditModeProvider), isTrue);
    expect(find.byIcon(Icons.close), findsNWidgets(4));
  });

  testWidgets('长按后不抬手继续拖，松手把新顺序落库', (WidgetTester tester) async {
    await pumpGrid(tester);
    expect(await orderedTypes(), <String>[
      'weight', 'dewormInternal', 'bath', 'vaccine',
    ]);

    // 体重是 wide、独占第一行；把它按住拖到最后一块的位置上。
    final Offset start = tester.getCenter(find.byType(TileCard).first);
    final Offset end = tester.getCenter(find.byType(TileCard).last);

    final TestGesture gesture = await tester.startGesture(start);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await gesture.moveTo(end);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      await orderedTypes(),
      <String>['dewormInternal', 'bath', 'vaccine', 'weight'],
      reason: '拖到最后一位就该排到最后一位',
    );
  });
```

同一文件继续：

```dart
  testWidgets('点 ✕ 后磁贴被软删除，且能从抽屉重新加回来',
      (WidgetTester tester) async {
    await pumpGrid(tester);
    await tester.longPress(find.byType(TileCard).first);
    await tester.pump();

    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();

    expect(await orderedTypes(), isNot(contains('weight')));
    // 软删除 + 部分唯一索引仍然工作：同类型能再加回来。
    expect(await tiles.add(catId, RecordType.weight), isTrue);
  });

  testWidgets('双击 small 磁贴换成 wide', (WidgetTester tester) async {
    await pumpGrid(tester);
    await tester.longPress(find.byType(TileCard).first);
    await tester.pump();

    // 第二块是体内驱虫，small。
    await tester.tap(find.byType(TileCard).at(1));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byType(TileCard).at(1));
    await tester.pumpAndSettle();

    final List<Tile> list = await tiles.watchForCat(catId).first;
    expect(
      list.firstWhere((Tile t) => t.recordType == 'dewormInternal').size,
      TileSize.wide,
    );
  });

  testWidgets('8 格已满时双击放大被拒绝并提示', (WidgetTester tester) async {
    // 种子 5 格，再加 3 块 small 顶满 8 格。
    await tiles.add(catId, RecordType.temperature);
    await tiles.add(catId, RecordType.checkup);
    await tiles.add(catId, RecordType.brushing);
    expect(await tiles.usedSlots(catId), 8);

    await pumpGrid(tester);
    await tester.longPress(find.byType(TileCard).first);
    await tester.pump();

    await tester.tap(find.byType(TileCard).at(1));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byType(TileCard).at(1));
    await tester.pumpAndSettle();

    expect(find.text('先移除一个'), findsOneWidget);
    final List<Tile> list = await tiles.watchForCat(catId).first;
    expect(
      list.firstWhere((Tile t) => t.recordType == 'dewormInternal').size,
      TileSize.small,
      reason: '放不下就不该改',
    );
  });
```

同一文件继续，收尾：

```dart
  testWidgets('拖拽每换一次位就触发一次触觉反馈', (WidgetTester tester) async {
    final FakeHaptics haptics = FakeHaptics();
    await pumpGrid(tester, haptics: haptics);

    final Offset start = tester.getCenter(find.byType(TileCard).first);
    final Offset end = tester.getCenter(find.byType(TileCard).last);

    final TestGesture gesture = await tester.startGesture(start);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    final int afterPickUp = haptics.clicks;
    expect(afterPickUp, 1, reason: '抬起磁贴时响一次');

    await gesture.moveTo(end);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(haptics.clicks, greaterThan(afterPickUp), reason: '换位时还要再响');
  });

  testWidgets('删到一块不剩时显示空态并自动退出编辑态',
      (WidgetTester tester) async {
    for (final RecordType type in <RecordType>[
      RecordType.weight,
      RecordType.dewormInternal,
      RecordType.bath,
    ]) {
      await tiles.remove(catId, type);
    }

    await pumpGrid(tester);
    await tester.longPress(find.byType(TileCard).first);
    await tester.pump();

    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();

    expect(find.text('还没有磁贴 · 从下面抽屉添加'), findsOneWidget);
    expect(container.read(tileEditModeProvider), isFalse);
  });
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `flutter test test/features/tile_edit_mode_test.dart`

Expected: FAIL —— 第一个测试就过不去：长按现在只会走 `CreamCard` 的按压动画，`tileEditModeProvider` 仍是 `false`，而且 `TileCard` 还没有被 `TileGrid` 使用。

- [ ] **Step 3: 重写 TileGrid（第一部分：状态与同步）**

`lib/features/home/widgets/tile_grid.dart` 全文替换。第一部分：

```dart
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/colors.dart';
import '../../../core/theme/motion.dart';
import '../../../core/theme/shapes.dart';
import '../../../core/utils/haptics.dart';
import '../../../core/widgets/cream_card.dart';
import '../../../data/db/database.dart';
import '../../../data/models/enums.dart';
import '../../../data/models/record_type.dart';
import '../../../data/providers.dart';
import '../tile_edit_mode.dart';
import 'slot_transition.dart';
import 'tile_card.dart';
import 'tile_content.dart';
import 'tile_layout.dart';

/// 首页磁贴网格。2 列，wide 占满一行、small 占半行。
///
/// 用 Stack + [SlotTransition] 而不是 Wrap：布局由 [layoutTiles] 这个纯函数
/// 算出每块的 Rect，让位、落位、换尺寸重排全都成为 Rect 变化的副产品。
class TileGrid extends ConsumerStatefulWidget {
  const TileGrid({
    required this.catId,
    required this.accent,
    this.onOpenRecord,
    super.key,
  });

  final String catId;
  final Color accent;
  final TileRecordOpener? onOpenRecord;

  @override
  ConsumerState<TileGrid> createState() => _TileGridState();
}
```

同一文件继续：

```dart
class _TileGridState extends ConsumerState<TileGrid>
    with SingleTickerProviderStateMixin {
  /// 单个 controller 驱动全部磁贴的抖动，不是每块一个。
  late final AnimationController _jiggle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  /// 工作顺序。已过滤未知类型，与 layout.slots 共用同一套下标。
  List<Tile> _order = const <Tile>[];

  int? _dragIndex;
  Rect? _dropFrom;
  final Set<String> _removing = <String>{};

  @override
  void dispose() {
    _jiggle.dispose();
    super.dispose();
  }

  /// 拖拽中或有磁贴正在播离场动画时，忽略来自 stream 的列表。
  ///
  /// 否则拖到一半列表被重置、手上的磁贴会跳。落库后 stream 推回的顺序
  /// 与 _order 一致，自然收敛。
  void _sync(List<Tile> fromDb) {
    if (_dragIndex != null || _removing.isNotEmpty) return;
    // 必须可增删：拖拽换位靠 insert/removeAt 就地改这个列表。
    final List<Tile> next = knownTiles(fromDb).toList();
    if (_sameOrder(next, _order)) return;
    _order = next;
  }

  static bool _sameOrder(List<Tile> a, List<Tile> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id || a[i].size != b[i].size) return false;
    }
    return true;
  }
```

- [ ] **Step 4: 重写 TileGrid（第二部分：拖拽、删除、换尺寸）**

同一文件继续：

```dart
  void _onDragStarted(int index) {
    _jiggle.repeat();
    ref.read(tileEditModeProvider.notifier).enter();
    ref.read(hapticsProvider).selectionClick();
    setState(() {
      _dragIndex = index;
      _dropFrom = null;
    });
  }

  void _onDragUpdate(DragUpdateDetails details, TileLayout layout) {
    final int? from = _dragIndex;
    if (from == null) return;

    final RenderBox? box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;

    final int to = insertionIndexFor(
      layout: layout,
      localPosition: box.globalToLocal(details.globalPosition),
    );
    if (to == from) return;

    setState(() {
      _order.insert(to, _order.removeAt(from));
      _dragIndex = to;
    });
    ref.read(hapticsProvider).selectionClick();
  }

  Future<void> _onDragEnd(DraggableDetails details) async {
    final List<String> ids = _order.map((Tile t) => t.id).toList();
    setState(() {
      _dragIndex = null;
      // 从手指离开的位置弹回格子，避免 feedback 原地消失、
      // 真磁贴在别处闪现的接缝。
      _dropFrom = Rect.fromLTWH(details.offset.dx, details.offset.dy, 0, 0);
    });

    try {
      await ref.read(tileRepositoryProvider).reorder(ids);
    } catch (_) {
      if (!mounted) return;
      // 不假装成功：丢弃局部顺序，让 stream 把落库前的顺序推回来。
      setState(() => _order = const <Tile>[]);
      _toast('排序没保存成功');
    }
  }
```

`_dropFrom` 只需要一个起点坐标，尺寸由 `SlotTransition` 用目标 rect 的尺寸补齐，所以宽高给 0 即可——`Rect.lerp` 会把尺寸也一起补间，磁贴从一个点长回原尺寸，正好是「弹回来」的观感。

同一文件继续——删除与换尺寸：

```dart
  /// TileCard 已经播完离场动画才会调到这里。
  Future<void> _remove(Tile tile) async {
    final RecordType? type = RecordType.fromStorageKey(tile.recordType);
    if (type == null) return;

    _removing.add(tile.id);
    try {
      await ref.read(tileRepositoryProvider).remove(widget.catId, type);
    } finally {
      _removing.remove(tile.id);
    }
    if (!mounted) return;

    // 一块不剩就没有可编辑的对象了，退出编辑态。
    if (_order.length <= 1) {
      ref.read(tileEditModeProvider.notifier).exit();
      _jiggle.stop();
    }
  }

  Future<void> _toggleSize(Tile tile) async {
    final TileSize next =
        tile.size == TileSize.wide ? TileSize.small : TileSize.wide;

    final bool ok = await ref
        .read(tileRepositoryProvider)
        .setSize(widget.catId, tile.id, next);

    if (!mounted || ok) return;
    _toast('先移除一个');
  }

  void _toast(String message) {
    // 规格动画 30 的猫爪胶囊 Toast 留给里程碑 7 统一替换。
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(borderRadius: AppShapes.pill),
        duration: const Duration(seconds: 3),
      ),
    );
  }
```

`_removing` 在这里只用于挡住 `_sync`：离场动画本身由 `TileCard` 内部的 controller 负责，父级不必知道它播到哪一帧。

- [ ] **Step 5: 重写 TileGrid（第三部分：build）**

同一文件继续：

```dart
  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<Tile>> fromDb = ref.watch(tilesProvider(widget.catId));
    final bool editing = ref.watch(tileEditModeProvider);
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);

    if (!editing && _jiggle.isAnimating) _jiggle.stop();

    return fromDb.when(
      loading: () => const SizedBox(height: kTileHeight),
      error: (Object e, StackTrace s) => Text('磁贴加载失败：$e'),
      data: (List<Tile> list) {
        _sync(list);
        if (_order.isEmpty) return const _EmptyGrid();

        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final TileLayout layout =
                layoutTiles(tiles: _order, width: constraints.maxWidth);

            return SizedBox(
              height: layout.height,
              child: Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  for (final (int i, TileSlot slot) in layout.slots.indexed)
                    SlotTransition(
                      key: ValueKey<String>(slot.tile.id),
                      rect: slot.rect,
                      from: i == _dragIndex ? _dropFrom : null,
                      reduceMotion: reduceMotion,
                      child: _draggable(
                        index: i,
                        slot: slot,
                        layout: layout,
                        editing: editing,
                        reduceMotion: reduceMotion,
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
```

`MediaQuery.disableAnimationsOf(context)` 只订阅这一个字段，页面尺寸变化不会触发整个网格重建。

同一文件继续——`_draggable` 与入场错峰：

```dart
  Widget _draggable({
    required int index,
    required TileSlot slot,
    required TileLayout layout,
    required bool editing,
    required bool reduceMotion,
  }) {
    final Widget card = TileCard(
      tile: slot.tile,
      accent: widget.accent,
      editing: editing,
      jiggle: _jiggle,
      reduceMotion: reduceMotion,
      onOpenRecord: widget.onOpenRecord,
      onRemove: () => _remove(slot.tile),
      onToggleSize: () => _toggleSize(slot.tile),
    );

    final Widget body = LongPressDraggable<String>(
      data: slot.tile.id,
      // delay 恒为 kLongPressTimeout，编辑态里也不设成 0：磁贴最多能排到
      // 5 行、手机上要竖向滚动，delay 0 会让拖拽识别器抢掉滚动手势。
      delay: kLongPressTimeout,
      onDragStarted: () => _onDragStarted(index),
      onDragUpdate: (DragUpdateDetails d) => _onDragUpdate(d, layout),
      onDragEnd: _onDragEnd,
      feedback: _Feedback(size: slot.rect.size, child: card),
      childWhenDragging: const SizedBox.shrink(),
      child: card,
    );

    // 入场错峰只在非编辑态播一次；编辑态里重排时不该再淡入一遍。
    if (editing) return body;
    return body
        .animate(delay: AppDurations.stagger * index)
        .fadeIn(duration: AppDurations.normal)
        .moveY(
          begin: 24,
          end: 0,
          duration: AppDurations.normal,
          curve: AppCurves.smooth,
        )
        .scaleXY(
          begin: 0.92,
          end: 1,
          duration: AppDurations.normal,
          curve: AppCurves.smooth,
        );
  }
}
```

同一文件末尾——抬起的 feedback 与空态：

```dart
/// 拖拽中跟着手指的那一层。在 Overlay 里，天然浮在所有磁贴之上；
/// Overlay 不给约束，所以必须显式定尺寸。
class _Feedback extends StatelessWidget {
  const _Feedback({required this.size, required this.child});

  final Size size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);

    return Transform.scale(
      scale: 1.05,
      child: SizedBox.fromSize(
        size: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: AppShapes.tile,
            boxShadow: AppShapes.lifted(palette),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _EmptyGrid extends StatelessWidget {
  const _EmptyGrid();

  @override
  Widget build(BuildContext context) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);

    return SizedBox(
      height: kTileHeight,
      child: Center(
        child: Text(
          '还没有磁贴 · 从下面抽屉添加',
          style: TextStyle(fontSize: 14, color: palette.textSecondary),
        ),
      ),
    );
  }
}
```

`TileRecordOpener` 的 typedef 现在住在 `tile_card.dart` 里，`tile_grid.dart` 通过 `export` 或直接 import 复用；`home_page.dart` 原本从 `tile_grid.dart` 取这个类型，为了不改它的 import，在 `tile_grid.dart` 顶部加一行：

```dart
export 'tile_card.dart' show TileRecordOpener;
```

- [ ] **Step 6: 运行测试**

Run: `flutter test test/features/tile_edit_mode_test.dart`

Expected: PASS，7 个测试全绿。

若「长按后不抬手继续拖」这条失败且顺序完全没变，先确认 `_onDragUpdate` 里 `insertionIndexFor` 收到的是**局部**坐标——忘记 `globalToLocal` 会让索引恒为 0。

Run: `flutter test` 与 `flutter analyze`

Expected: 全绿；`No issues found!`

- [ ] **Step 7: 提交**

```bash
git add lib/features/home/widgets/tile_grid.dart test/features/tile_edit_mode_test.dart
git commit -m "feat: add tile drag reorder and edit gestures"
```

---

## Task 8: 首页接线、抽屉淡出与退出路径

**Files:**

- Modify: `lib/features/home/home_page.dart`
- Modify: `lib/features/drawer/category_drawer.dart`
- Modify: `test/features/home_page_test.dart`

- [ ] **Step 1: 写会失败的测试**

在 `test/features/home_page_test.dart` 末尾追加。文件里已有 `pumpApp` 和真实数据库的 `setUp`，直接复用：

```dart
  testWidgets('长按磁贴后顶部出现编辑条，点「完成」退出', (WidgetTester tester) async {
    await pumpApp(tester);
    expect(find.text('拖动排序 · 双击换尺寸'), findsNothing);

    await tester.longPress(find.text('体重'));
    await tester.pumpAndSettle();
    expect(find.text('拖动排序 · 双击换尺寸'), findsOneWidget);

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.close), findsNothing);
  });

  testWidgets('编辑态下返回键退出编辑态而不是退出页面',
      (WidgetTester tester) async {
    await pumpApp(tester);
    await tester.longPress(find.text('体重'));
    await tester.pumpAndSettle();

    await simulateSystemBack();
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.close), findsNothing);
    expect(find.text('体重'), findsOneWidget, reason: '页面还在');
  });
```

同一文件继续：

```dart
  testWidgets('点网格空白处退出编辑态；点磁贴本体不退出也不开弹窗',
      (WidgetTester tester) async {
    await pumpApp(tester);
    await tester.longPress(find.text('体重'));
    await tester.pumpAndSettle();

    // 磁贴本体：不退出、不开记录弹窗。
    await tester.tap(find.text('体重'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.close), findsWidgets, reason: '还在编辑态');
    expect(find.text('保存'), findsNothing, reason: '编辑态里单击不开弹窗');

    // 猫名那一行是纯文本，点击会穿透到底层退出层。
    await tester.tap(find.text('咕噜'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.close), findsNothing);
  });

  testWidgets('编辑态时抽屉把手淡出', (WidgetTester tester) async {
    await pumpApp(tester);
    expect(find.byKey(const ValueKey<String>('category-drawer-panel')),
        findsOneWidget);

    await tester.longPress(find.text('体重'));
    await tester.pumpAndSettle();

    final Opacity wrapper = tester.widget<Opacity>(
      find.ancestor(
        of: find.byKey(const ValueKey<String>('category-drawer-panel')),
        matching: find.byType(Opacity),
      ).first,
    );
    expect(wrapper.opacity, 0);
  });

  testWidgets('非编辑态单击磁贴仍即时打开记录弹窗', (WidgetTester tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('体重'));
    // 只 pump 一帧转场时长：双击识别器若把单击拖慢，这里就抓不到弹窗。
    await tester.pump(AppDurations.transition);

    expect(find.text('保存'), findsOneWidget);
  });
```

测试文件顶部补两行 import：`import 'package:flutter/material.dart';`（已有则跳过）与 `import 'package:cat_app/core/theme/motion.dart';`

若 `simulateSystemBack()` 在当前 Flutter 版本不可用，改用 `await tester.binding.handlePopRoute();`，断言不变。

- [ ] **Step 2: 运行测试确认失败**

Run: `flutter test test/features/home_page_test.dart`

Expected: 新增的 5 条中前 4 条 FAIL——找不到「拖动排序 · 双击换尺寸」，因为编辑条还没有挂上首页。最后一条「单击即时打开弹窗」应当已经 PASS（回归基线）。

- [ ] **Step 3: 首页接线**

`lib/features/home/home_page.dart` 的 `_HomeScaffold` 改成 `ConsumerWidget`，`Stack` 按「退出层 → 内容 → 抽屉 → 编辑条」的顺序组装：

```dart
class _HomeScaffold extends ConsumerWidget {
  const _HomeScaffold({required this.cat, required this.accent});

  final Cat? cat;
  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);
    final bool editing = ref.watch(tileEditModeProvider);

    return PopScope(
      canPop: !editing,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) ref.read(tileEditModeProvider.notifier).exit();
      },
      child: Scaffold(
        backgroundColor: palette.background,
        body: SafeArea(
          child: cat == null
              ? _Empty(palette: palette)
              : Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    // 最底层：编辑态时接住落到空白处的点击。
                    // 靠命中测试穿透空白区域生效——不要给它套 IgnorePointer，
                    // 也不要在它上方压一层不透明 Container。
                    if (editing)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () =>
                            ref.read(tileEditModeProvider.notifier).exit(),
                      ),
                    _content(context),
                    CategoryDrawer(
                      catId: cat!.id,
                      onOpenRecord: (RecordType type) =>
                          showRecordSheet(context, catId: cat!.id, type: type),
                    ),
                    Align(
                      alignment: Alignment.topCenter,
                      child: EditModeBar(
                        visible: editing,
                        onDone: () =>
                            ref.read(tileEditModeProvider.notifier).exit(),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
```

`_content(context)` 就是原来那棵 `CustomScrollView`，整段原样搬进一个私有方法，内容不变。

**不要给 `EditModeBar` 再包一层 `SafeArea`。** `home_page.dart` 现有结构已经是 `body: SafeArea(child: Stack(...))`，编辑条作为该 `Stack` 的子节点本就在安全区内，再包一层会得到双倍顶部内距。

`home_page.dart` 顶部补两行 import：

```dart
import 'tile_edit_mode.dart';
import 'widgets/edit_mode_bar.dart';
```

- [ ] **Step 4: 抽屉在编辑态淡出**

`lib/features/drawer/category_drawer.dart` 的 `build` 里，把返回的 `Stack` 包一层。`_CategoryDrawerState` 已经是 `ConsumerState`，直接 `ref.watch`：

```dart
  @override
  Widget build(BuildContext context) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);
    final bool editing = ref.watch(tileEditModeProvider);

    return IgnorePointer(
      ignoring: editing,
      child: AnimatedOpacity(
        opacity: editing ? 0 : 1,
        duration: AppDurations.normal,
        child: LayoutBuilder(
          // 原有的 LayoutBuilder 内容一行不改
        ),
      ),
    );
  }
```

补 import：`import '../../core/theme/motion.dart';` 与 `import '../home/tile_edit_mode.dart';`

反方向的冲突不用管：抽屉展开时已经铺了一层全屏 backdrop 接住所有点击（`category_drawer.dart:105`），首页磁贴收不到长按。

- [ ] **Step 5: 运行测试**

Run: `flutter test test/features/home_page_test.dart`

Expected: PASS，全文件绿。

Run: `flutter test` 与 `flutter analyze`

Expected: 全绿；`No issues found!`

- [ ] **Step 6: 提交**

```bash
git add lib/features/home/home_page.dart lib/features/drawer/category_drawer.dart \
  test/features/home_page_test.dart
git commit -m "feat: connect tile edit mode to home"
```

---

## Task 9: 全量验收与里程碑提交

**Files:**

- Modify: `docs/superpowers/plans/2026-09-04-plan-3-tile-edit-mode.md`（只在有证据后勾选）
- Modify: `.superpowers/sdd/progress.md`（每个 task 一行）

- [ ] **Step 1: 跑完整验收集**

```bash
flutter test
flutter analyze
flutter build windows --debug
flutter build web
```

Expected: 四条命令都 exit 0。没有 Android SDK 时记录确切的环境限制，有 SDK 则 `flutter build apk --debug` 也必须过。

- [ ] **Step 2: 人工验收**

`flutter run -d windows`，逐条确认：

1. 长按任意磁贴 → 全体开始抖动，各块相位不同（不是整齐地一起摆）
2. 同一次长按不抬手继续移动 → 该块被抬起、放大、阴影加深，其余磁贴让位
3. 松手 → 磁贴从手指位置弹回格子并轻微过冲，顺序保持
4. 重启 App → 顺序仍是拖过之后的顺序（确认落库而非只改了内存）
5. 双击 small → 变 wide，同排磁贴重排；再双击 → 变回 small
6. 把格子填到 8 格后双击 small → 弹出「先移除一个」，磁贴不变
7. 点 ✕ → 磁贴缩小旋转飞走，其余归位；该类型能从抽屉重新加回来
8. 删到一块不剩 → 显示「还没有磁贴 · 从下面抽屉添加」且自动退出编辑态
9. 三条退出路径都有效：「完成」、点空白处、返回键（Windows 上试 Esc/返回手势，没有则只验前两条）
10. 编辑态时抽屉把手看不见也点不到；退出后恢复
11. 编辑态下切猫 → 自动退出编辑态
12. 系统「减少动画」开关打开后 → 不抖动、位移变短、删除只淡出

发现的任何问题先补一个会失败的测试，再修，不要直接改完就算。

- [ ] **Step 3: 更新计划与台账**

只勾选有证据的复选框。`.superpowers/sdd/progress.md` 追加，格式与里程碑 3 一致：

```text
Task 1: complete (commit <base7>..<head7>, tests <command>, review clean)
```

- [ ] **Step 4: 提交里程碑**

```bash
git add docs/superpowers/plans/2026-09-04-plan-3-tile-edit-mode.md .superpowers/sdd/progress.md
git commit -m "chore: verify tile edit mode milestone"
```

---

## Plan Self-Review

**1. 规格覆盖**

| 规格 | 落到哪个 Task |
|---|---|
| §2.1 编辑态 provider、切猫自动退出 | Task 2 |
| §2.2 拖拽中的临时顺序留在局部 state | Task 7（`_order` / `_dragIndex` / `_removing`） |
| §2.3 三条退出路径与命中测试穿透 | Task 8 |
| §2.4 抽屉淡出 | Task 8 |
| §3.2 布局贪心与留空位 | Task 1 |
| §3.3 最近中心的插入索引 | Task 1 |
| §3.4 未知类型前置过滤、下标对齐 | Task 1（`knownTiles`）+ Task 7（`_sync`） |
| §4.1 顶部编辑条 | Task 6 + Task 8 |
| §4.2 `LongPressDraggable` 与 `delay` 决定 | Task 7 |
| §4.3 ① 抖动、单 controller、稳定相位 | Task 5 + Task 7 |
| §4.3 ② 抬起 1.05 与流动让位、落位起点 | Task 4（`SlotTransition`）+ Task 7（`_Feedback` / `_dropFrom`） |
| §4.3 ③ 先动画后落库 | Task 5（`_remove`）+ Task 7 |
| §4.3 ④ 双击换尺寸、满格拒绝 | Task 5 + Task 7（`_toggleSize`） |
| §4.4 减弱动画三处退化 | Task 4 / Task 5 / Task 7（`reduceMotion`） |
| §5 六条边界 + SnackBar 提示 | Task 7（`_sync` / `_onDragEnd` catch / `_toggleSize` / `_EmptyGrid` / `_toast`）+ Task 2 |
| §6 测试策略 | Task 1 / 4 / 5 / 7 / 8 |
| §7 文件清单 | Task 1–8 全覆盖 |
| §8 抽屉两处不符 | 明确留给里程碑 7，不在本计划内 |

补记两处与规格的差异，均已在对应 Task 内标注理由：

1. `hapticsProvider` 挪到 `lib/core/utils/haptics.dart` 而非规格 §7.2 写的 `lib/data/providers.dart`——避免 `core/widgets/wheel_picker.dart` 反向依赖 `data/`。
2. 规格 §4.4 的「线性补间」实为 `AppDurations.micro` + `AppCurves.smooth`——守住「全 App 只用 AppCurves 四条曲线」这条纪律，不引入 `Curves.linear`。

规格 §6.2 把「编辑态下切猫自动退出」列为 widget 测试，本计划放在 Task 2 的 provider 单测里覆盖，并列进 Task 9 的人工验收第 11 条；不再重复写一遍 widget 测试。

**2. 占位符扫描**

无 `TBD` / `TODO` / 「稍后实现」。三处「搬既有代码」的指令（`_content(context)`、`CreamCard` 加字段、抽屉包一层）都指向仓库里已存在的具体代码位置，不是待填空白。

**3. 类型一致性**

- `TileRecordOpener` 在 `tile_card.dart` 定义、`tile_grid.dart` 用 `export ... show` 转出，`home_page.dart` 的既有 import 不用改
- `kJiggleKey` 只在 `tile_card.dart` 声明一份，测试 import 它
- `TileCard` 的构造参数在「Interfaces」与实现两处一致，均无 `isRemoving`（离场动画的进度由 `TileCard` 内部持有，父级只需要 `_removing` 挡住 `_sync`）
- `layoutTiles` / `insertionIndexFor` / `knownTiles` 的签名在 Task 1 的接口块与实现块一致
- `AppShapes.lifted`（Task 4 定义）→ `_Feedback`（Task 7 使用）
- `CreamCard.onDoubleTap`（Task 5 新增）→ `TileCard`（同 Task 使用）
- `hapticsProvider`（Task 3 迁移）→ `WheelPicker`（同 Task）与 `_TileGridState`（Task 7）
- `SlotTransition` 的 `rect` / `from` / `reduceMotion`（Task 4）→ Task 7 的调用点参数名一致

**4. 风险**

`_onDragUpdate` 用「最近中心」判定插入位置，`wide` 与 `small` 中心的水平位置差异会让某些空位归属反直觉（例如空半格离 `wide` 中心更近）。这不影响正确性——落库顺序总是合法的，且 Task 1 已有针对空位的测试锁住行为。若人工验收时手感不佳，调整方式是给 `wide` 的中心加权，而不是改回矩形命中。













































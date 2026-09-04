# 首页磁贴编辑态 · 设计规格

日期：2026-09-04
状态：已确认
项目：`cat_app`（Flutter 3.44.8 / Dart 3.12.2）
里程碑：4 · 编辑态
上游规格：`docs/superpowers/specs/2026-07-31-cat-app-design.md` §4.8 与动画 24–27

---

## 1. 范围

里程碑 4 是一个纯 UI / 手势 / 动画的里程碑：不改 schema，不改 Repository。数据层在里程碑 1 已经就位并有测试覆盖——`TileRepository.reorder(List<String>)`（`tile_repository.dart:102`）与 `setSize(catId, tileId, size)`（`tile_repository.dart:119`），当时的注释就写明「编辑态拖拽结束时调用一次」。

### 1.1 做

| 项 | 对应上游 |
|---|---|
| 长按进入编辑态，同一手势直接拖 | §4.8 |
| 拖拽排序，其余磁贴流动让位，松手落库 | 动画 25 |
| 全体抖动 ±0.8°，各自不同相位 | 动画 24 |
| ✕ 删除，缩小旋转飞走 | 动画 26 |
| 双击切 small ↔ wide，同排重排 | 动画 27 |
| 顶部编辑条：「完成」+ 手势提示 | 新增，见 §4.1 |

### 1.2 不做

磁贴新增（抽屉已负责）· 跨猫拖拽 · 磁贴分组 · 删除的 Undo（软删除且能从抽屉一键加回，不需要）· 设置页「减弱动画」开关（里程碑 8）· 抽屉的两项动画补齐（里程碑 7，见 §8）

### 1.3 三条已确认的交互决定

1. **长按后不抬手直接拖** —— 长按进入编辑态的那一下同时就是拖拽的开始，不要求抬手再按一次
2. **顶部编辑条给出明确的「完成」出口** —— Windows/Web 预览没有 Android 返回键；且「双击换尺寸」是个无法自发现的手势，需要一行提示告知
3. **混排留下的半行空位就空着** —— 所见即 `sortOrder`，不自动把后面的 small 提上来填洞

---

## 2. 状态归属

### 2.1 全局只放一个 bool

编辑态要被三处读到：顶部编辑条（在 `_HomeScaffold`）、`TileGrid`、`CategoryDrawer`。跨 widget，所以进 Riverpod。

```dart
// lib/features/home/tile_edit_mode.dart
final NotifierProvider<TileEditMode, bool> tileEditModeProvider =
    NotifierProvider<TileEditMode, bool>(TileEditMode.new);

class TileEditMode extends Notifier<bool> {
  @override
  bool build() {
    // 切猫时自动退出：否则会拿着 A 猫的编辑态操作 B 猫的磁贴。
    // 显式写出 <String?>，否则 analyzer 推断 StateT 失败（could_not_infer）。
    ref.listen<String?>(selectedCatIdProvider, (String? _, String? _) {
      state = false;
    });
    return false;
  }

  void enter() => state = true;
  void exit() => state = false;
}
```

切猫自动退出放在 `build()` 里而不是 UI 侧，是为了不依赖某个 widget「记得」做这件事。

**已知缺口，留给里程碑 5：** 这条只覆盖「用户主动切猫」。若猫被删除，`selectedCatProvider` 会回退到第一只（`providers.dart:70-76`），但 `selectedCatIdProvider` 本身不变，所以 listener 不触发，编辑态会带着旧猫的状态继续操作新猫的磁贴——正是这条机制想防的事。删猫功能属于里程碑 5「档案与详情」，届时必须一起处理。

### 2.2 拖拽中的临时顺序不进 provider

`_order`（工作顺序）、`_dragIndex`（正在拖的索引）、`_removing`（正在播离场动画的 id 集合）都留在 `_TileGridState` 的局部 state。

它们每帧都变，放进 provider 会让顶部编辑条和抽屉跟着一起重建——而这两处只关心那个 bool。

### 2.3 三条退出路径

| 路径 | 实现 |
|---|---|
| 顶部编辑条「完成」 | 直接 `exit()` |
| 点网格空白处 | 编辑态时在 `Stack` 的**祖先**挂一个 `GestureDetector`，`onTap: editing ? exit : null` |
| 返回键 | `PopScope(canPop: !editing)`，仅编辑态时拦截 |

**退出层必须是祖先，不能是 `Stack` 最底层的兄弟节点。** 最初的设计是「铺在 `Stack` 最底层，靠命中测试穿透空白区」，实测在本 Flutter 版本上那一层收不到任何点击——`ScrollView.hitTestBehavior` 默认就是 `HitTestBehavior.opaque`（`scrollable.dart:136`，文档明写「prevents targets behind this Scrollable from receiving events」），而 `CustomScrollView` 铺满整页；`RenderStack.defaultHitTestChildren` 在第一个报命中的子节点上就 return，排在它下面的兄弟根本不参与命中测试。把 `CustomScrollView` 改成 `deferToChild` 能让退出层收到点击，但同时会让「从空白处拖动滚动页面」失效（滚动手势同样要靠 `Scrollable` 在命中链上），是用一个真实回归换一条退出路径，不可取。

祖先方案成立的依据是手势竞技场的顺序：祖先的识别器最后进场，任何更深的识别器都赢在它前面。磁贴的 `CreamCard` 始终挂着 `onTapDown`/`onTapUp`，所以点磁贴是磁贴赢；「完成」按钮、猫咪头像同理；只有谁都不接的空白处才轮到退出层。

**这一层必须常驻、只切 `onTap`，不能按 `editing` 增删。** 否则长按抬起磁贴的那一帧网格之上多一层 widget，会改变 Element 身份、导致 `LongPressDraggable` 的 State 被 dispose，那一次拖拽被静默丢掉。

顺带纠正一处最初的错误前提：猫名那行文字**不会**让点击穿透——`RenderParagraph.hitTestSelf` 恒返回 true（`rendering/paragraph.dart:824`），文字是吃点击的。


### 2.4 抽屉

`CategoryDrawer` watch `tileEditModeProvider`，为真时 `AnimatedOpacity` 淡出到 0 并套 `IgnorePointer`。

反方向的冲突不存在：抽屉展开时已经铺了一层全屏 backdrop 接住所有点击（`category_drawer.dart:105`），首页磁贴根本收不到长按。不需要额外处理。

---

## 3. 布局

### 3.1 为什么自绘而不用现成方案

排除的两条路线：

- **第三方 reorderable grid 包** —— 这类包基本都假设等尺寸格子，`wide` 占满一行的 span 支持不了；弹簧曲线与抖动相位也被包内实现锁死，与 `AppCurves` 那套统一手感冲突，还要往依赖清单外加一个包
- **保留 `Wrap` + 内置 `Draggable`/`DragTarget`** —— `Wrap` 的子元素换位时是硬跳、没法补间，做「流动让位」得套一堆 `AnimatedSwitcher`；且 `DragTarget` 天然是**交换**语义，本规格要的是**插入让位**语义

自绘的收益：把本里程碑最容易出错的部分（混合尺寸的排布与空位规则）压成一个不依赖 widget 树的纯函数，用普通 `test()` 就能覆盖边界，不必写 `testWidgets` 去量像素。所有让位与重排动画则成为 `Rect` 变化的副产品。

### 3.2 布局纯函数

```dart
// lib/features/home/widgets/tile_layout.dart
class TileSlot {
  const TileSlot({required this.tile, required this.rect});
  final Tile tile;
  final Rect rect;
}

class TileLayout {
  const TileLayout({required this.slots, required this.height});
  final List<TileSlot> slots;
  final double height;   // 供 Stack 外层的 SizedBox 用
}

TileLayout layoutTiles({
  required List<Tile> tiles,
  required double width,
  double gap = 12,
  double tileHeight = 112,
});
```

贪心规则，维护 `row` 与 `col ∈ {0, 1}`：

- `wide`：若 `col != 0` 先换行；占满整行；之后 `row++, col = 0` —— 这一步正是空位的来源
- `small`：落在 `(row, col)`；`col == 0` 则 `col = 1`，否则 `row++, col = 0`

坐标：`smallWidth = (width - gap) / 2`、`x = col * (smallWidth + gap)`、`y = row * (tileHeight + gap)`。总高度 `= (maxRow + 1) * tileHeight + maxRow * gap`，空列表为 0。

`[wide, small, wide, small]` 的结果（§1.3 决定三）：

```
╭───────────────────────╮
│        体重  wide       │
╰───────────────────────╯
╭──────────╮
│  驱虫     │   （空着）
╰──────────╯
╭───────────────────────╮
│        体温  wide       │
╰───────────────────────╯
╭──────────╮
│  洗澡     │   （空着）
╰──────────╯
```

### 3.3 插入索引判定

同一文件里的第二个纯函数：

```dart
int insertionIndexFor({
  required TileLayout layout,   // 必须是「不含被拖那一块」的其余 n−1 块的布局
  required Offset localPosition,
});
```

**返回指针应该插到第几块之前**（`[0, n]`），判据是阅读顺序：先比行（按 `tileHeight + gap` 分桶，这样指针落在两行之间那 12 px 间隙里也有确定答案、不出现死区），同行再比水平中心。

**传进去的布局必须排除被拖的那一块。** 这条是防抽动的关键，人工验收时踩到过。最初的实现是「返回中心点离指针最近的那个 slot 的索引」并且把被拖磁贴自己也排进布局，那样会形成反馈环——被拖块换到新下标后改变了贪心换行的结果、把自己的中心挪离指针，于是「换回去」反而更近。指针不动，顺序就在两个排列之间每帧来回翻，每块磁贴的 `SlotTransition` 被中途重定目标、反向飞回，用户看到的就是「抽动，位置先回退一点再到既定位置」。`wide` 是放大器：它占满整行、会换行、还留洞，一动整个行打包结果就大改。

排除自己之后，其余磁贴的相对顺序在一次拖拽里恒定，目标下标只取决于指针位置、与被拖块当前下标无关——「算下标 → 换位 → 重排 → 再算下标」这个闭环**一轮即到不动点**，是构造上的保证而非经验观察。

教训记在测试策略里（§6.1）：只在**静态**布局上取值的单测永远发现不了闭环不收敛，必须单独测那个闭环。


### 3.4 未知类型必须前置过滤

从 stream 同步 `_order` 时就过滤掉 `RecordType.fromStorageKey(t.recordType) == null` 的行。**`_order`、`layout.slots`、`insertionIndexFor` 返回的索引因此始终共用同一套下标**，不需要在三者之间做映射。

现在的做法是渲染时返回 `SizedBox.shrink()` 静默跳过（`tile_grid.dart:107`）。若不提前过滤，布局函数会给这种行分配一个 slot，页面上就多出一个点不动的幽灵格子。

代价是 `reorder()` 收到的 id 列表不含未知类型的行，那些行的 `sortOrder` 不会被重新编号，可能与新编号重复。这无害：排序只按 `sortOrder` 升序取，重复时次序任意，而这些行本来就不渲染。不为它们额外写迁移逻辑——本版本不认识的类型只可能来自更高版本写下的数据，正确的归宿是升级 App，不是在这里猜。


---

## 4. 手势与动画

### 4.1 顶部编辑条

进入编辑态时从上方滑入的胶囊条：左「完成」文字按钮，中间灰字「拖动排序 · 双击换尺寸」。

```
╭─────────────────────────────╮
│  完成    拖动排序 · 双击换尺寸    │
╰─────────────────────────────╯

  ╭─────────────────────────╮ ✕
  │  体重   4.2 kg           │
  ╰─────────────────────────╯
  ╭─────────╮ ✕  ╭─────────╮ ✕
  │ 驱虫 32天 │    │ 洗澡 12天 │
  ╰─────────╯    ╰─────────╯
```

放在 `_HomeScaffold` 的 `Stack` 顶部（`Positioned(top: 0)`），`AnimatedSlide` + `AnimatedOpacity` 进出，`AppDurations.normal` / `AppCurves.emphasized`。**浮在内容上方而不挤压布局**，否则进入编辑态时整页会跳一下。

### 4.2 长按 → 拖拽的连续交接

用内置 `LongPressDraggable`。它内部是 `DelayedMultiDragGestureRecognizer`，天生就做「按住不动等满延时，然后同一根手指继续拖」这件事，正是 §1.3 决定一要的手感，不必自己写识别器。

```dart
LongPressDraggable<String>(
  data: tile.id,
  delay: kLongPressTimeout,
  onDragStarted: () { editMode.enter(); haptics.selectionClick(); },
  onDragUpdate: _onDragUpdate,      // 只用它的 globalPosition
  onDragEnd: _persist,
  feedback: /* scale 1.05 + 加深阴影，用 SizedBox 固定成该磁贴尺寸 */,
  childWhenDragging: const SizedBox.shrink(),
  child: /* 正常磁贴 */,
)
```

**不用 `DragTarget`。** 插入位置自己按 §3.3 的几何算，才能拿到插入让位而不是两块交换。

`onDragUpdate` 里把 `globalPosition` 经网格的 `RenderBox.globalToLocal` 转成局部坐标，算出目标索引；与被拖块当前索引不同就在 `_order` 里搬过去、`setState`，并触发一次 `haptics.selectionClick()`。

**`delay` 恒为 `kLongPressTimeout`，编辑态里也不设成 0。** 磁贴最多能排到 5 行（8 格用 `wide/small` 交替留洞时），手机上会超出一屏需要竖向滚动；`delay: 0` 会让磁贴的拖拽识别器抢掉滚动手势。代价是编辑态里重排第二块要再长按一次；收益是滚动不坏，而第一次进入编辑态的那次拖拽依然连续。

### 4.3 四个动画

**① 抖动 ±0.8°，各自不同相位**（动画 24）

`_TileGridState` 里**一个** `AnimationController` `repeat()` 驱动全部磁贴，不是每块一个：

```dart
final double phase = (tile.id.hashCode % 1000) / 1000;
angle = 0.8 * pi / 180 * sin(2 * pi * (controller.value + phase));
```

相位取自 `id.hashCode` 而非 `Random()`：对同一块磁贴稳定（每次进编辑态一致，可被测试断言），块之间又互不同相。同相位会像机器，异相位才像活的。

controller 由 `_TileGridState` 持有，以 `Animation<double>` 传进 `TileCard`；`TileCard` 自己算相位并包一层 `RepaintBoundary`——性能预算对循环动画的硬要求。正在被拖的那块不抖。

**② 抬起 1.05 + 其余流动让位**（动画 25）

抬起就是 `feedback`，它在 Overlay 里，天然浮在所有磁贴之上。

让位是布局函数的副产品：`Rect` 一变，磁贴自己走。但**不用 `AnimatedPositioned`**——它只吃 `Curve`，而上游规格把 `spring` 明确指给了「磁贴落位」。改用 `slot_transition.dart`：

```dart
// rect 变了就用弹簧从旧 rect 走到新 rect
_spring.animateWith(SpringSimulation(AppCurves.spring, 0, 1, 0));
// build: Positioned.fromRect(rect: Rect.lerp(_from, _to, _spring.value)!)
```

一个 0→1 的 controller 配 `SpringSimulation`，再 `Rect.lerp`。欠阻尼会让 `value` 过冲到 1.02 左右，`Rect.lerp` 在 t > 1 时正常外插，果冻感就出来了——与 `cream_card.dart:58` 已有的做法同源。首次 build 直接吸附，不播动画。

松手时把 `onDragEnd` 给的 `details.offset` 喂给弹簧当起点，磁贴从手指离开的位置弹回格子，避免「feedback 原地消失、真磁贴在别处闪现」的接缝。

**③ ✕ 删除：缩小旋转飞走**（动画 26）

✕ 叠在磁贴右上角外侧，编辑态时 `scale 0→1` 弹簧淡入。

**必须先播动画、后落库。** 若先调 `remove()`，`tilesProvider` 的 stream 立刻推回新列表、磁贴直接从树上消失，离场动画没有机会播。所以点 ✕ 后该 id 先进 `_removing` 集合、磁贴留在 `_order` 里保住自己的 slot 并播 `scale 1→0` + `rotate 0→0.4 rad`（`AppDurations.normal`），动画结束才调 `TileRepository.remove()`。其余磁贴的归位仍由布局函数负责。

**④ 双击换尺寸：同排重排**（动画 27）

双击直接 `setSize()`，这里不需要「先动画后落库」——stream 推回新 `size`，布局函数产出新 `Rect`，`SlotTransition` 自动补间。

`setSize()` 返回 `false`（放大后超 8 格）时提示「先移除一个」，与抽屉满格时的文案统一，磁贴不动。

顺带一个好处：双击与单击共存通常会让单击延迟 300 ms，但**编辑态里单击磁贴不做任何事**（不开记录弹窗），所以没有可感知的冲突；非编辑态不挂双击识别器，单击开弹窗依旧即时。

### 4.4 减弱动画

`MediaQuery.disableAnimations` 为真时：抖动完全不播（静态 0°）、落位与让位改成 `AppDurations.micro` + `AppCurves.smooth` 的短补间（去掉弹簧过冲，但保留位置在变的连续感）、删除只淡出不旋转。设置页里的「减弱动画」开关是里程碑 8 的事，本阶段只接系统无障碍这一路。

---

## 5. 边界与错误处理

| 情形 | 处理 |
|---|---|
| 拖拽中 stream 推来新列表 | **忽略同步**。`_dragIndex != null` 或 `_removing` 非空时跳过从 provider 同步 `_order`，否则拖到一半列表被重置、手上的磁贴会跳。落库后 stream 推回的顺序与 `_order` 一致，自然收敛 |
| `reorder()` 落库失败 | 丢弃局部 `_order`、重新从 stream 同步（回到落库前的顺序）+ 提示「排序没保存成功」。不假装成功 |
| 双击放大超 8 格 | 提示「先移除一个」，磁贴不动 |
| 删到一块不剩 | 显示空态「还没有磁贴 · 从下面抽屉添加」，并**自动退出编辑态**（没有可编辑的对象了） |
| 数据库里有本版本不认识的 `recordType` | 见 §3.4，喂给布局函数前过滤 |
| 切猫 | 见 §2.1，`ref.listen` 自动退出 |

提示文案本阶段用套了奶油风格的 `SnackBar`。上游规格动画 30 那个「带猫爪图标的胶囊 Toast」留给里程碑 7 统一替换——本阶段只有两处需要提示，不值得为它提前造一个全局组件。

---

## 6. 测试策略

### 6.1 单元测试 `test/features/tile_layout_test.dart`

纯函数，不起 widget：

- 4 块全 `small` → 2 行 2 列，逐个断言 `Rect`
- `wide` 落在 `col == 1` 时换行，**前一行留下空位**——这条直接锁住 §1.3 决定三
- `[wide, small, wide, small, small, small]` 共 8 格 → 5 行，总高度 `5 * 112 + 4 * 12`
- 空列表 → `height == 0`、`slots` 为空
- 含未知 `recordType` → 被过滤，不占 slot
- `insertionIndexFor`：指针在某块中心 → 该索引；指针落在空位里 → 最近中心的索引；指针在网格下方 → 最后一个索引

### 6.2 Widget 测试 `test/features/tile_edit_mode_test.dart`

- 长按磁贴 → 编辑条出现、✕ 出现、抽屉把手消失
- 三条退出路径各一条：「完成」/ 点网格空白 / 返回键；点磁贴本体不退出也不开记录弹窗
- 编辑态下切猫 → 自动退出
- 长按 + 拖到另一块位置 + 松手 → **读回数据库**断言 `sortOrder` 是新顺序，不只看 UI
- 拖拽中每次换位调用一次 `Haptics.selectionClick()`（fake 断言调用次数）
- 点 ✕ → 离场动画结束后 DB 里 `deletedAt` 非空，且该类型能从抽屉重新加回来（验证软删除 + 部分唯一索引仍然工作）
- 双击 `small` → DB 里 `size` 变 `wide`，布局收成一行
- 8 格已满时双击 `small` → 提示「先移除一个」且 DB 里 `size` 不变
- 删到一块不剩 → 空态出现且编辑态已退出
- `disableAnimations` 为真 → 抖动不播（断言旋转角恒为 0）

### 6.3 回归

`test/features/home_page_test.dart` 补一条：非编辑态单击磁贴仍**即时**打开记录弹窗——防止双击识别器把单击拖慢或吞掉。

---

## 7. 文件清单

`tile_grid.dart` 现在 134 行，把拖拽状态机、抖动、✕、弹簧位移全塞进去会到 400 行左右。趁这次拆开，拆完每个文件都在 150 行内。

### 7.1 新增

| 文件 | 职责 |
|---|---|
| `lib/features/home/tile_edit_mode.dart` | `tileEditModeProvider` 与 `TileEditMode` |
| `lib/features/home/widgets/tile_layout.dart` | `TileSlot` / `TileLayout` / `layoutTiles` / `insertionIndexFor` |
| `lib/features/home/widgets/tile_card.dart` | 单块磁贴外观 + 抖动 + ✕ + 双击（从 `tile_grid.dart` 的私有 `_TileCard` 提出） |
| `lib/features/home/widgets/slot_transition.dart` | 弹簧位移 widget |
| `lib/features/home/widgets/edit_mode_bar.dart` | 顶部编辑条 |
| `test/features/tile_layout_test.dart` | §6.1 |
| `test/features/tile_edit_mode_test.dart` | §6.2 |

### 7.2 修改

| 文件 | 改动 |
|---|---|
| `lib/features/home/widgets/tile_grid.dart` | `Wrap` 换成 `Stack`；`ConsumerWidget` → `ConsumerStatefulWidget`（要持 `_order` / `_dragIndex` / `_removing` / 抖动 controller） |
| `lib/features/home/home_page.dart` | 挂编辑条、全屏退出层、`PopScope` |
| `lib/features/drawer/category_drawer.dart` | 编辑态时淡出 + `IgnorePointer` |
| `lib/core/utils/haptics.dart` | 接收从 `record_form_controller.dart:78` 迁来的 `hapticsProvider`。编辑态现在也要用它，它不再是录入专属的了；放在 core 而非 `data/providers.dart`，是为了让 `core/widgets/wheel_picker.dart` 能直接取用而不反向依赖 data 层 |
| `lib/core/widgets/wheel_picker.dart` | 改成 `ConsumerStatefulWidget`，`haptics` 为 null 时从 `hapticsProvider` 取。现状是 5 个调用点都没传这个可选参数，上游规格 §4.4 的「每滚过一格触觉反馈」是死代码 |
| `lib/core/widgets/cream_card.dart` | 新增 `onDoubleTap`，与 `onTap` 共用同一个 `GestureDetector` |
| `lib/core/theme/shapes.dart` | 新增 `AppShapes.lifted`（拖拽抬起时的加深阴影） |
| `test/features/home_page_test.dart` | §6.3 的回归 |

---

## 8. 探索时发现的两处与上游规格不符

都在抽屉里，都**不在本里程碑范围**，记录在此以免遗忘：

1. **三档吸附没有动画。** `category_drawer.dart:51` 的 `_animateTo` 实际只是 `setState(() => _height = clamped)`——名字叫 animateTo，行为是瞬间跳到目标高度，收下的 `velocity` 参数没被使用。上游动画 14 要的是「跟手拖拽 + 三档**弹簧**吸附」，跟手那半是对的，吸附那一下是硬跳。

2. **抽屉展开时首页内容没有 `scale 0.94` + 高斯模糊。** 只实现了变暗那一层（`category_drawer.dart:109` 的 10% 黑）。结构原因清楚：`CategoryDrawer` 是 `CustomScrollView` 的兄弟节点，从自己内部没法变换兄弟。要补得把缩放与模糊提到 `_HomeScaffold`，由抽屉的展开进度驱动。

**两项都留给里程碑 7「动画打磨」**，那正是它的职责（31 项动画逐一落实）。现在插进来会让本里程碑的范围失焦。本里程碑对抽屉只做一件事：读 `tileEditModeProvider` 然后淡出。







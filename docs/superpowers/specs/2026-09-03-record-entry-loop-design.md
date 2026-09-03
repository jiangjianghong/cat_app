# 猫咪健康档案 App · 录入闭环设计规格

日期：2026-09-03
状态：已确认
项目：`cat_app`（Flutter 3.44.8 / Dart 3.12.2）

## 1. 目标与范围

本阶段对应一期里程碑 3，在现有首页、Drift 数据库、Repository 和 Riverpod Provider 基础上完成可实际使用的记录录入闭环：

1. 首页底部分类抽屉展示 4 类 16 种记录。
2. 点击首页磁贴或抽屉记录行打开统一 `RecordSheet`。
3. 16 种记录按 `RecordFormKind` 复用 6 种表单。
4. 时间、备注、照片和保存反馈由统一外壳处理。
5. 照片支持选择、压缩、本地持久化、失败回滚和孤儿清理。
6. 保存后依靠现有 Drift Stream 自动刷新磁贴，不增加全局刷新事件。
7. 抽屉可添加或移除首页磁贴，并执行 8 格上限。

本阶段不实现：已有记录编辑、历史详情页、长按编辑态、拖拽排序、双击切换磁贴尺寸、提醒通知、猫咪档案、首次启动引导、导出导入，以及 31 项动画的全量打磨。与本闭环直接相关的抽屉、弹窗、滚筒和保存反馈动画在本阶段实现。

## 2. 核心方案

采用“统一录入状态 + 6 种表单组件”。各组件不直接访问数据库或文件系统，保存副作用集中在服务层。

```text
首页磁贴 / 抽屉行
        ↓
RecordSheet + RecordFormBody
        ↓
RecordFormController<RecordDraft>
        ↓ 校验通过
RecordSubmissionService
        ├─ PhotoStore.commitPendingPhotos()
        └─ RecordRepository.add()
                ↓
             Drift Stream
                ↓
        tileStateProvider / 首页磁贴
```

### 2.1 组件边界

`RecordSheet`

- 负责标题、拖动条、共享时间区、共享备注区、共享照片区和保存按钮。
- 根据 `RecordType.form` 选择一种 `RecordFormBody`。
- 管理弹窗的容器变形、键盘避让和保存反馈，不包含字段业务规则。

`RecordDraft`

- 不可变值对象，字段包括 `catId`、`type`、`occurredAt`、`numValue`、`textValue`、`extra`、`note`、`pendingPhotos` 和 `isSubmitting`。
- `note` 是统一备注字段；入库时写入 `extraJson` 的保留键 `note`。
- `pendingPhotos` 只描述临时选择内容，弹窗取消时不产生正式文件。

`RecordFormController`

- 使用 Riverpod `Notifier` 管理一份 `RecordDraft`。
- 提供按字段命名的方法，不向 Widget 暴露可变集合。
- 根据 `RecordType` 校验草稿，调用 `RecordSubmissionService`，并把错误映射为中文用户提示。

`RecordFormBody`

- 6 个独立 Widget：`NumericForm`、`ChipsForm`、`SegmentedForm`、`TimeOnlyForm`、`NarrativeForm`、`CompositeForm`。
- 只渲染类型专属字段并调用 controller，不保存、不读文件、不直接调用 Repository。

`RecordSubmissionService`

- 编排照片正式写入和数据库新增记录。
- 数据库写入失败时删除本次已生成的全部正式照片。
- 返回新增的 `CatRecord`，由 `RecordSheet` 决定何时播放成功动画和关闭。

`PhotoStore`

- 统一暴露选择、预览读取、压缩提交、删除和孤儿枚举接口。
- UI 只持有逻辑路径或待提交照片对象，不依赖 `dart:io`。

## 3. RecordType 表单元数据

继续把类型差异收敛在 `RecordType`，新增以下元数据：

- `entryLabel`：芯片输入或描述字段的中文标签。
- `entryHint`：输入为空时的短提示。
- `options`：分段类型的稳定存储键、中文标签和图标。
- `allowsPhotos`：是否默认展示照片入口。
- `requiresExpandedTime`：是否默认展示时分选择。

稳定存储键使用英文 lowerCamelCase，中文只用于显示。6 种表单的映射如下：

| 表单 | 记录类型 | 字段映射 | 校验 |
|---|---|---|---|
| numeric | 体重、体温 | `numValue` | 必填且位于 `NumericSpec.min...max` |
| chips | 体内驱虫、体外驱虫、体检、用药、换粮 | `textValue` | 可空；纯空白归一为 `null` |
| segmented | 疫苗 | `extra.vaccineKind` | 必须选择，默认 `trivalent` |
| timeOnly | 洗澡、剪指甲、梳毛、刷牙、清耳、换猫砂 | 无类型专属字段 | 时间有效即可 |
| narrative | 日记 | `textValue` + `extra.mood` | 心情、正文、照片至少一项非空；默认不预选心情 |
| composite | 异常记录 | `textValue` + `extra.anomalyKind` | 必须选择类型；选择 `other` 时描述必填 |

疫苗选项：

| 存储键 | 显示名 |
|---|---|
| `trivalent` | 猫三联 |
| `rabies` | 狂犬 |
| `quadrivalent` | 猫四联 |
| `other` | 其他 |

日记心情选项：

| 存储键 | 显示名 |
|---|---|
| `happy` | 开心 |
| `calm` | 平静 |
| `cuddly` | 撒娇 |
| `sleepy` | 困倦 |
| `unwell` | 不舒服 |

异常选项：

| 存储键 | 显示名 |
|---|---|
| `vomiting` | 呕吐 |
| `softStool` | 软便 |
| `appetiteLoss` | 不吃饭 |
| `lowEnergy` | 精神差 |
| `other` | 其他 |

芯片类字段标签分别为：体内驱虫/体外驱虫“药品名称”、体检“医院”、用药“药品名称”、换粮“粮食品牌”。

## 4. 历史芯片

`RecordRepository.watchRecentTextValues(catId, type, limit: 6)` 提供响应式历史芯片：

- 只读取未删除且 `textValue` 非空的同猫同类型记录。
- 去掉首尾空白后按文本去重。
- 同一个值以最近一次 `occurredAt` 决定顺序。
- 最多返回 6 项。
- 点击芯片写入 `RecordDraft.textValue`；仍允许输入新值。

历史芯片查询属于 Repository 读取接口，UI 不直接访问 Drift。

## 5. 时间与备注

- 初始时间为打开弹窗时的“今天·此刻”。
- 快捷项为“今天 / 昨天 / 前天 / 自定义”。选择前三项时保留当前选中的时分，只改变年月日。
- 自定义日期使用年、月、日三列滚筒；切换年月时将非法日期钳制到当月最后一天。
- 时分选择默认折叠；日记和异常记录默认展开。
- 未来时间不允许保存；用户选择未来时间时在时间区就地提示。
- 统一备注按需展开并写入 `extraJson.note`；纯空白不落库。

## 6. 数值滚筒

- 使用 `ListWheelScrollView.useDelegate` 与 `FixedExtentScrollController`。
- `diameterRatio: 1.6`、`perspective: 0.004`、`useMagnifier: true`、`magnification: 1.25`。
- 整数与一位小数分列，中央高亮胶囊使用猫咪主题色 12% 透明度。
- 选中行左右显示小猫爪图标，未选中项按距离降低透明度并缩小。
- 每跨一格通过可注入 `Haptics` 接口调用一次 `selectionClick()`。
- 体重和体温优先定位到该猫该类型最近一次有效数值；没有历史值时分别定位到 4.0 kg 和 38.5 ℃。

## 7. 分类抽屉

`CategoryDrawer` 与首页放在同一个 `Stack`，不是新路由。

- 三档高度：把手态 64 logical pixels、半屏态可用高度的 52%、全屏态覆盖 SafeArea 内可用高度。
- 根据拖动终点和速度选择最近吸附点，使用全局 `AppCurves.spring`。
- 抽屉展开时首页内容缩放至 0.94、变暗，并只使用一个 `BackdropFilter`。
- 内容按 `RecordType.grouped` 分为身体数据、健康医疗、日常护理、生活日常。
- 点击行本体打开对应 `RecordSheet`。
- 点击右侧添加/移除按钮调用 `TileRepository`。8 格已满时添加按钮禁用并提示“先移除一个”。
- 本阶段新增磁贴使用默认 `small`；体重仍使用 `wide`。调整尺寸留到里程碑 4。
- 添加时图标沿抛物线飞向网格空位并落位回弹；移除时执行反向飞行动画。

## 8. RecordSheet 与保存反馈

- 首页磁贴提供源 `Rect`，弹窗从该矩形按 `AppCurves.emphasized` 变形到圆角 32 的面板。
- 抽屉行提供行图标位置作为源；无法取得源位置时使用底部缩放淡入作为降级。
- 面板高度随表单类型和键盘变化，但不得超过 SafeArea。
- 保存按钮提交期间禁用，避免重复写入。
- 成功反馈约 900 ms：按钮收圆并显示对勾，面板缩回来源位置，随后磁贴由 Drift Stream 更新并撒开 15 枚猫爪粒子。
- 粒子由一个 `CustomPainter` 绘制并包在 `RepaintBoundary` 内。
- 关闭或系统返回时，若正在提交则忽略；其余情况直接丢弃草稿。

## 9. 照片链路

### 9.1 用户能力

- 每条记录最多 6 张照片。
- Android/iOS 提供相机与相册；桌面和 Web 只提供文件/相册选择，不展示不可用的相机入口。
- 日记和异常记录默认展开照片区；其他类型从共享“照片”入口展开。
- 选择后立即显示缩略图，可在保存前移除。

### 9.2 逻辑路径与持久化

数据库统一保存逻辑相对路径 `photos/<uuid>.jpg`。

- Android、iOS、Windows、macOS、Linux：文件位于 `<AppDocuments>/photos/<uuid>.jpg`。
- Web：以相同逻辑路径作为 IndexedDB `cat_app_photos/photos` object store 的键，值为 JPEG bytes。
- `PhotoStore.readBytes(relativePath)` 屏蔽文件系统与 IndexedDB 差异，缩略图统一使用 bytes 渲染。

### 9.3 压缩

- 输出 JPEG，质量 85，最长边不超过 1600 pixels，保留方向正确的像素结果。
- Android/iOS/macOS 优先使用 `flutter_image_compress`。
- Windows/Linux/Web 使用纯 Dart `image` 后端；CPU 密集解码和编码不阻塞 UI isolate。
- 文件名使用 UUID v4，不复用选择器提供的原文件名。

### 9.4 提交与清理

1. 选图阶段只保存 `PendingPhoto`，不写正式目录。
2. 提交时逐张压缩并写入正式存储，收集逻辑路径。
3. 全部照片写入后调用 `RecordRepository.add(photoPaths: paths)`。
4. 任一步失败时删除本次已写入的正式照片，数据库不留半条记录。
5. App 启动后异步读取未删除猫头像和未删除记录引用的全部逻辑路径，删除不在引用集合中的照片。
6. 孤儿清理失败只记录诊断信息，不阻塞首页启动。

后续记录删除功能必须先经 `RecordRepository` 软删除，再删除其照片；删除失败的照片由下次孤儿清理兜底。

## 10. 校验与错误处理

- 所有校验在 `RecordFormController` 内完成，并返回稳定错误类型；Widget 只负责中文展示。
- 用户取消选图视为无操作，不显示错误。
- 权限拒绝显示“未获得相机/照片权限，可在系统设置中开启”。
- 图片损坏、格式不支持、压缩失败、文件写入失败显示对应提示并保留草稿。
- 数据库写入失败显示“保存失败，请重试”，保留字段和待选照片。
- 保存失败不播放成功动画，不关闭弹窗。
- Drawer 或磁贴流异常使用局部错误态，不让整个首页白屏。

## 11. 可访问性与性能

- 自动读取 `MediaQuery.disableAnimations`。开启时取消容器变形、抛物线和粒子，改为 120 ms 淡入淡出；数据与操作能力不变。
- 所有图标按钮提供语义标签和不小于 48×48 的点击区域。
- 表单可随系统字体放大并滚动，不使用依赖固定高度的正文区域。
- 抽屉仅在展开时启用单个模糊层。
- 照片解码使用缩略尺寸，网格不直接解码原始大图。
- 粒子、进度动画与缩略图列表使用 `RepaintBoundary` 隔离重绘。

## 12. 测试与验收

### 单元测试

- `RecordDraft` 的默认值、不可变更新和字段归一化。
- 6 种表单的全部校验分支，包括数值上下界、未来时间、空日记和异常“其他”描述。
- 记录字段到 `numValue`、`textValue`、`extraJson`、`photoPaths` 的映射。
- 历史芯片去重、最近使用排序、类型隔离和 6 项上限。
- `PhotoStore` 的缩放、JPEG 输出、逻辑路径、删除与孤儿清理。
- `RecordSubmissionService` 在图片或数据库失败时的补偿删除。

### Widget 测试

- 数值滚筒选中值、历史值预定位与每格触觉反馈。
- 6 种表单按 `RecordFormKind` 正确装配。
- 快捷日期、自定义日期钳制和时分展开。
- 备注、照片选择、6 张上限、预览与移除。
- 分类抽屉三档吸附、分组、行点击、磁贴添加/移除和 8 格提示。
- 从首页磁贴与抽屉进入同一个 `RecordSheet`。
- 保存期间防重复提交，成功后数据库新增记录并更新磁贴，失败时保留弹窗。
- 系统减弱动画下不执行粒子与长转场。

### 验收命令与手动检查

1. `flutter test` 全部通过。
2. `flutter analyze` 零警告。
3. `flutter run -d windows` 可完成抽屉、6 种表单、文件选图、保存和首页回流。
4. Android debug 构建成功；可用设备存在时验证相机、相册、权限拒绝和触觉反馈。
5. Chrome 可完成录入与 IndexedDB 照片持久化，刷新后缩略图仍可读取。

不使用 golden 测试；动画界面采用行为断言与人工视觉验收。

## 13. 依赖与工程影响

新增运行依赖：

- `image_picker`：移动端相机与各平台图片选择。
- `flutter_image_compress`：受支持平台的原生压缩。
- `image`：Windows/Linux/Web 压缩回退。
- `idb_shim`：Web 照片对象存储。
- `path`：安全拼接本地路径。

现有 Drift 表结构足以承载本阶段，不修改 schemaVersion。新增代码仍遵守“所有数据库写操作只经过 Repository 层”，UI 与 Drift 表不直连。

# 猫咪健康档案 App · 一期设计规格

日期：2026-07-31
状态：已确认
项目：`cat_app`（Flutter 3.44.8 / Dart 3.12.2）

---

## 1. 背景与目标

记录家养猫咪的日常与健康数据：体重、洗澡、驱虫、疫苗等。核心诉求有三条：

1. **录入要快** —— 不能全靠手输，用滚筒轮盘、历史芯片、一键打卡等方式把打字量压到最低
2. **页面要极其美观** —— 奶油治愈系视觉，明确的形状语言与配色体系
3. **动画要非常丰富** —— 动效是产品的核心体验，不是装饰

### 一期范围

本地优先的完整 App：所有页面、全部录入交互、31 项动画、本地提醒。数据层预埋同步字段但**不实现云同步**。

### 二期范围（不在本规格内）

账号体系、云数据库、图片云存储、家庭组共享、冲突合并。

### 已确认的前提

| 项目 | 决定 |
|---|---|
| 目标平台 | 手机优先（Android 竖屏），Windows/Chrome 可跑用于开发预览 |
| 数据存储 | 一期纯本地，二期接云 |
| 猫咪数量 | 2–3 只，顶部头像切换 + 整页主题色转场 |
| 记录范围 | 身体数据 / 健康医疗 / 日常护理 / 生活日常，共 16 种 |
| 视觉风格 | 奶油治愈系（Soft Cream），含深色模式 |
| 到期提醒 | App 内待办 + 本地系统推送 |
| 主交互 | 可定制磁贴仪表盘 + 底部分类抽屉 |

### 一期明确不做（YAGNI）

账号云同步家人共享 · 多语言（只中文）· 平板横屏适配 · 记录搜索 · 桌面小组件 · 数据分析与 AI 建议 · 体重医学参考区间判断（涉品种年龄，容易误导用户）

---

## 2. 信息架构

### 2.1 页面清单

| 页面 | 入口 | 职责 |
|---|---|---|
| 首页仪表盘 | 启动即达 | 猫咪切换器 + 磁贴网格 + 抽屉把手 |
| 分类抽屉 | 首页底部上拉 | 16 种记录项按四类分组；点击记录 / 加到首页 |
| 记录弹窗 | 点磁贴、点抽屉项 | 按类型渲染表单，轮盘录入 |
| 项目详情 | 磁贴「查看全部」 | 单类型的历史列表 + 趋势图 |
| 猫咪档案 | 点顶部头像 | 基本资料、体重曲线、全部记录时间线 |
| 猫咪编辑 | 档案页编辑 / 新增猫 | 头像、名字、生日、品种等 |
| 设置 | 右上齿轮 | 深色模式、提醒开关、导出导入、减弱动画、关于 |

**不设底部 TabBar。** 抽屉已承担「全部功能」的角色，再加 Tab 是冗余。首页是唯一主场。

### 2.2 16 种记录类型

| 分类 | 类型 |
|---|---|
| 身体数据 | 体重、体温 |
| 健康医疗 | 体内驱虫、体外驱虫、疫苗、体检、用药 |
| 日常护理 | 洗澡、剪指甲、梳毛、刷牙、清耳 |
| 生活日常 | 换粮、换猫砂、异常记录、日记 |

### 2.3 磁贴系统

- 每只猫**独立的磁贴布局**，互不干扰
- 2 列网格，磁贴分两种尺寸：**wide** 占 2 格、**small** 占 1 格
- 上限 **8 格**；加满时抽屉的 `+` 变灰并提示「先移除一个」
- 新建猫默认 4 块：体重（wide）、体内驱虫（small）、洗澡（small）、疫苗（small）
- 磁贴展示样式三种：
  - `value` —— 有数值的类型，显示当前值 + 趋势（体重、体温）
  - `countdown` —— 显示倒计时 + 进度环
  - `elapsed` —— 显示「N 天前」
- **`countdown` 与 `elapsed` 由该猫该类型的提醒规则 `enabled` 动态决定**，不硬编码在类型元数据里。洗澡默认不启用提醒，磁贴显示「12 天前」；用户在设置里为洗澡开启 30 天周期后，同一块磁贴自动切换成倒计时环。`value` 类型（体重、体温）不参与此切换
- 无任何记录时显示「还没记过 · 点击添加」，不显示假倒计时

### 2.4 三条交互约定

1. 抽屉是**跟手上拉的悬浮面板**，三档吸附（把手 / 半屏 / 全屏），不是跳转新页面
2. 记录弹窗**从被点的磁贴位置放大展开**，关闭时缩回原位
3. 猫咪切换器在顶部，横向头像条，切换时整页主题色过渡到该猫专属色

---

## 3. 数据模型与存储

### 3.1 表结构

所有主键使用 **UUID v4**（非自增），所有表带 `createdAt / updatedAt / deletedAt` 三件套——这即是同步预埋位的全部内容。

```
cats
  id              TEXT PK (uuid)
  name            TEXT NOT NULL
  avatarPath      TEXT NULL        相对路径 photos/<uuid>.jpg
  birthday        INTEGER NULL     epoch ms
  gender          TEXT             male | female | unknown
  breed           TEXT NULL
  isNeutered      INTEGER          0 | 1
  adoptedAt       INTEGER NULL
  themeColorIndex INTEGER          指向调色板索引，不存原始色值
  sortOrder       INTEGER
  createdAt / updatedAt / deletedAt   INTEGER

records
  id          TEXT PK (uuid)
  catId       TEXT FK → cats.id
  type        TEXT             16 种枚举之一
  occurredAt  INTEGER          事件发生时间 epoch ms
  numValue    REAL NULL        体重 kg / 体温 ℃
  textValue   TEXT NULL        药名 / 粮牌子 / 日记正文 / 备注
  extraJson   TEXT NULL        类型特有字段，如 {"vaccineKind":"猫三联"}
  photoPaths  TEXT NULL        JSON 数组字符串
  createdAt / updatedAt / deletedAt   INTEGER
  索引 (catId, type, occurredAt DESC)
  索引 (catId, deletedAt)

tiles
  id          TEXT PK (uuid)
  catId       TEXT FK → cats.id
  recordType  TEXT
  size        TEXT             small | wide
  sortOrder   INTEGER
  createdAt / updatedAt / deletedAt   INTEGER
  唯一约束 (catId, recordType) —— 未删除时

reminder_rules
  id            TEXT PK (uuid)
  catId         TEXT FK → cats.id
  recordType    TEXT
  intervalDays  INTEGER
  advanceDays   INTEGER        默认 3
  enabled       INTEGER        0 | 1
  createdAt / updatedAt / deletedAt   INTEGER
  唯一约束 (catId, recordType)
```

`themeColorIndex` 存调色板索引而非色值：换配色或切深色模式时，所有猫的主题色能整体跟随映射。

### 3.2 为什么 16 种记录共用一张 `records` 表

每种类型独立建表会变成 16 张表 + 16 个 DAO，而首页磁贴需要查询「每种类型的最近一条」，那就是 16 路 UNION，每次切猫都要跑一遍。

这些类型的字段高度重叠（都有时间、备注、照片），真正的差异只有一两个字段，用 `extraJson` 兜住即可。

代价：`extraJson` 无法被 SQL 索引或筛选。但本系统从不按其内容查询，只在渲染时解析——可以接受。

### 3.3 倒计时计算

```
下次到期日 = 该类型最近一条未删除记录的 occurredAt + intervalDays
剩余天数   = 下次到期日 - 今天（按自然日计算，不含时分）
```

无任何记录时不显示倒计时。逾期时显示负数天数并触发柔红光晕呼吸动画。

**默认周期建议值**（均可在设置中修改）：

| 类型 | intervalDays | 默认启用 |
|---|---|---|
| 体内驱虫 | 90 | 是 |
| 体外驱虫 | 30 | 是 |
| 疫苗 | 365 | 是 |
| 体检 | 180 | 是 |
| 剪指甲 | 14 | 是 |
| 洗澡 | 30 | 否 |
| 换猫砂 | 7 | 否 |
| 其余类型 | — | 无周期 |

### 3.4 技术选型：Drift（SQLite）

选择理由：

- **`Stream` 查询**是关键。记录一落库，磁贴自动收到新值并播放数字滚动动画，不需要手动 refresh 或全局事件总线
- 编译期类型安全的 SQL，比裸 `sqflite` 消除一整类运行时错误
- 正规 migration 机制，二期加同步字段不会破坏已有数据
- 跨平台，Windows/Web 可跑，满足桌面预览需求

排除项：Hive 无关系查询能力，做不了「按猫按类型取最近一条」；Isar 性能好但 v4 迁移期社区不稳定。

### 3.5 照片存储

- 路径 `<AppDocuments>/photos/<uuid>.jpg`，数据库只存相对路径
- 头像压缩至 512×512；日记与异常记录照片长边压至 1600，JPEG 质量 85
- 删除记录时同步删除文件
- 每次启动执行一次孤儿文件清理（DB 中无引用的文件）

### 3.6 同步预埋纪律

一期**不建同步队列表**，但强制一条约束：

> **所有写操作只能经过 Repository 层。UI 与 DAO 之间不允许直连。**

二期接云时，同步钩子只需挂在 Repository 上，UI 层一行不改。冲突策略预定为基于 `updatedAt` 的 LWW（last-write-wins）。

---

## 4. 录入交互

### 4.1 统一弹窗骨架

一个 `RecordSheet` 壳负责：展开/收起动画、时间选择、备注、照片、保存逻辑。各类型只提供一个 body widget。

```
╭───────────────────────────────╮
│           ▁▁▁▁▁               │  拖动条
│  ⊙ 体重                       │  类型标题 + 图标
│                               │
│      ╭───────────────╮        │
│      │   4  ·  1     │        │  ← 类型专属主控件区
│      │ ▸ 4  ·  2 ◂   │        │
│      │   4  ·  3     │        │
│      ╰───────────────╯        │
│             kg                │
│                               │
│   今天   昨天   前天   ⌄自定义  │  ← 所有类型共有
│                               │
│   ✎ 备注    ⊕ 照片            │  ← 折叠，点开才展开
│                               │
│        ╭───────────╮          │
│        │   保 存   │          │
│        ╰───────────╯          │
╰───────────────────────────────╯
```

### 4.2 表单类型归并

16 种类型的表单归并为 **6 个 widget**：

| 表单类型 | 覆盖类型 | 主控件 |
|---|---|---|
| `numeric` | 体重、体温 | 双列滚筒（整数 · 小数） |
| `chips` | 体内驱虫、体外驱虫、体检、用药、换粮 | 历史芯片 + 新增输入 |
| `segmented` | 疫苗 | 分段选择（猫三联/狂犬/猫四联/其他） |
| `timeOnly` | 洗澡、剪甲、梳毛、刷牙、清耳、换猫砂 | 无主控件，仅时间行 |
| `narrative` | 日记 | 心情表情横选 + 多行文本 + 多图 |
| `composite` | 异常记录 | 分段（呕吐/软便/不吃饭/精神差/其他）+ 描述 + 照片默认展开 |

**数值范围**：体重 0.5–15.0 kg（0.1 精度）；体温 35.0–42.0 ℃（0.1 精度）。

### 4.3 历史芯片

驱虫药名、猫粮牌子、医院名这类字段，用户实际反复使用同样的几个值。第二次录入起以芯片形式一点即选，无需打字。这比轮盘更能兑现「不是全部手输」。

实现：从 `records` 表按 `(catId, type)` 取 `textValue` 的 distinct 值，按最近使用时间排序，取前 6 个。

### 4.4 滚筒轮盘规格

- `ListWheelScrollView` + `FixedExtentScrollController`
- `diameterRatio: 1.6`，`perspective: 0.004` —— 明显的弧面透视
- `useMagnifier: true`，`magnification: 1.25` —— 选中项放大
- 选中项带主题色 12% 透明度的高亮胶囊底，左右各一枚小猫爪指示器
- 未选中项透明度按距离衰减 1.0 → 0.35，同时缩小
- **每滚过一格触发 `HapticFeedback.selectionClick()`** —— 手感的关键，成本极低
- **体重滚筒预定位到上次记录的值**，不从 0 开始。猫的周体重变化通常在 0.1–0.2 kg，只需微调一两格

### 4.5 时间选择

- 默认「今天 · 此刻」
- 快捷芯片行：`今天 / 昨天 / 前天 / ⌄自定义`
- 点「自定义」向下弹性展开年月日三列滚筒
- 具体时刻（时:分）默认折叠；`narrative` 与 `composite` 表单默认展开

### 4.6 保存反馈链（约 900 ms）

按钮宽度收缩变圆 → 显示对勾 → 弹窗缩回它来时的磁贴位置 → 磁贴数值逐位滚动到新值 → 15 枚猫爪印粒子撒开。

目的是让用户清楚看到「数据落到了哪儿」。

### 4.7 抽屉

每行结构：`图标 + 名称 + 当前状态摘要 + 右侧操作`，按四类分组。

- **点行本体** → 打开该类型的记录弹窗
- **点右侧 `+`** → 磁贴沿抛物线飞入首页网格空位，落位弹跳，周围磁贴让位
- 已在首页的行显示灰色标记，再点即移除（磁贴反向飞回抽屉）
- 首页 8 格满时 `+` 变灰并提示

一期不做抽屉内搜索——16 项不需要。

### 4.8 首页编辑态

- **长按任意磁贴**进入：全体轻微抖动 ±0.8°，**各自随机相位**（同相位会像机器，异相位才像活的）
- **拖拽排序**：被拖磁贴放大 1.05 + 阴影加深，其余流动让位，松手后 `sortOrder` 落库
- **`✕` 删除**：磁贴缩小旋转飞走，其余归位
- **双击磁贴**切换 small ↔ wide，同排磁贴重排
- 点空白处或返回键退出编辑态

---

## 5. 视觉系统

### 5.1 配色

**浅色模式**

```
背景     #FAF6F0  奶白
磁贴     #FFFFFF
变体面   #F3EDE4
文字主   #4A4238  暖深棕
文字次   #8B8178
文字弱   #B5ADA3
分隔线   #EDE5DA
逾期     #D96C6C  柔红
完成     #8FB88A
```

**猫咪主题色池**（每只猫选一个，切猫时整页过渡）

| 索引 | 名称 | 色值 |
|---|---|---|
| 0 | 奶橘 | `#E8A87C` |
| 1 | 豆绿 | `#A8C3A0` |
| 2 | 雾蓝 | `#7B9EA8` |
| 3 | 藕粉 | `#D4A5A5` |
| 4 | 燕麦 | `#C3B091` |
| 5 | 薰衣草 | `#A99BC1` |

**深色模式**使用暖黑而非纯黑：背景 `#1A1714`、磁贴 `#26211C`、文字 `#F0E9E0`，主题色统一提亮约 12% 以保持对比度。

### 5.2 阴影

**一律不使用黑色阴影**，改用暖棕双层叠加——这是奶油质感的关键：

```dart
BoxShadow(color: Color(0x0D8B6F4E), blurRadius: 8,  offset: Offset(0, 2)),
BoxShadow(color: Color(0x0A8B6F4E), blurRadius: 24, offset: Offset(0, 8)),
```

### 5.3 形状

磁贴圆角 24 · 弹窗顶部圆角 32 · 按钮胶囊（999）· 芯片圆角 16 · 头像圆形。

### 5.4 字体

**约束**：中文字体体积大，单字重 MiSans SC 约 9 MB，三个字重会给 APK 增加 27 MB。

**方案**：

- 中文正文用 **MiSans**，只打包 Regular(400) 与 Semibold(600) 两个字重
- 数字单独用 **Outfit**（圆润几何、纯拉丁、约 200 KB），开启 `FontFeature.tabularFigures()`
- 等宽数字是数字滚动动画不左右抖动的前提
- 若最终包体仍过大，对中文字体做常用 3500 字子集化，可压至每字重约 1.5 MB

### 5.5 动效常量

全 App 只使用这四条曲线，手感才统一：

| 名称 | 参数 | 用途 |
|---|---|---|
| `spring` | `SpringDescription(mass: 1, stiffness: 380, damping: 26)` | 按下回弹、落位、抽屉吸附 |
| `emphasized` | `Cubic(0.2, 0.0, 0.0, 1.0)` | 页面转场、容器变形 |
| `smooth` | `Curves.easeOutCubic` | 通用位移与淡入 |
| `gentle` | `Curves.easeInOutSine` | 呼吸、漂移等循环动画 |

**时长四档**：微交互 120 ms · 常规 240 ms · 转场 400 ms · 切猫 700 ms。

---

## 6. 动画清单（31 项）

### 入场

1. 启动页三枚猫爪印错峰盖下（scale + 随机 ±8° 旋转）→ 整体缩放淡出
2. 首页磁贴错峰浮起：每块延迟 40 ms，`translateY 24→0` + `scale 0.92→1` + 淡入
3. 顶部头像条从左依次弹入

### 磁贴

4. 按下 `scale 0.96` + 阴影收紧，弹簧回弹
5. 倒计时进度环绘制动画 0 → 目标值，1.2 s `easeOutCubic`
6. 体重迷你折线逐段绘制（`PathMetric` + clip），末端圆点持续脉搏
7. 逾期磁贴柔红光晕呼吸，1.6 s 循环
8. 数值变化时**逐位滚动**，而非整体淡入淡出
9. 长按前的预热：0.3 s 内轻微下压，暗示可长按

### 切猫

10. 头像放大移向中心，其余淡出
11. 整页主题色 700 ms 渐变（背景、磁贴描边、进度环同步变化）
12. 磁贴数据整批滚动到新猫的值（数值动画，非重建）
13. 背景漂浮光斑跟随换色

### 抽屉

14. 跟手拖拽 + 三档弹簧吸附（把手 / 半屏 / 全屏）
15. 展开时首页内容 `scale 0.94` + 高斯模糊 + 变暗
16. 抽屉内分组标题与行错峰淡入
17. `+` 加到首页：图标沿抛物线飞入网格空位，落位弹跳，周围磁贴让位
18. 移除时反向飞回抽屉

### 记录弹窗

19. 从磁贴位置容器变形展开（container transform），圆角 24 → 32
20. 滚筒弧面透视 + 距离衰减 + 每格触觉反馈
21. 切换记录类型时面板高度弹性变形（`timeOnly` 矮、`narrative` 高）
22. 「自定义时间」三列滚筒向下弹性推开，下方内容让位
23. 保存链：按钮收圆 → 打勾 → 缩回磁贴 → 15 枚猫爪粒子撒开

### 编辑态

24. 全体抖动 ±0.8°，各自随机相位
25. 拖拽抬起放大 1.05 + 阴影加深，其余流动让位
26. 删除时缩小旋转飞走
27. 双击切尺寸时同排重排

### 氛围

28. 下拉刷新是猫咪伸懒腰
29. 空状态是睡觉的猫 + 呼吸起伏 + Z 字飘出
30. Toast 胶囊从底部弹入，带猫爪图标，3 s 后滑出
31. 页面背景两三团极低透明度色斑，20 s 循环缓慢漂移，让静止页面也不显死板

---

## 7. 性能预算

动画密度高，必须定纪律，否则必然掉帧。

- 所有循环动画（呼吸、漂移、脉搏）包 `RepaintBoundary` 隔离，不牵连父级重绘
- `BackdropFilter` 仅在抽屉展开时使用**一次**，其余场景禁用——大面积实时模糊在中低端机上代价极高
- 粒子由单个 `CustomPainter` 一次性绘制，不使用 15 个独立 widget
- 磁贴增删走 `AnimatedList`，不整体 rebuild
- 设置中提供**「减弱动画」开关**，同时自动响应系统无障碍的 `disableAnimations`
- 目标 60 fps，高刷屏 120 fps

实现分工：`flutter_animate` 负责错峰、淡入、shimmer 等声明式动画；拖拽排序、滚筒、抽屉手势、粒子四块手写 `AnimationController` + `CustomPainter`。

---

## 8. 工程结构

### 8.1 核心抽象：`RecordType` 元数据

16 种类型若散落成满地 `switch`，工程会在第三周失控。定义枚举，每个值自带：

- 显示名、图标、所属分类
- **表单类型**（`numeric` / `chips` / `segmented` / `timeOnly` / `narrative` / `composite`）
- 默认提醒周期（`null` = 无周期）
- 磁贴展示样式（`countdown` / `value` / `elapsed`）
- 数值范围与单位

**新增一种记录类型 = 新增一个枚举值**，磁贴、抽屉、弹窗、提醒全部自动适配。这张表是整个工程复杂度的收敛点。

### 8.2 目录结构（feature-first）

```
lib/
  main.dart
  app/
    app.dart              根 widget、MaterialApp.router
    router.dart           go_router 配置
  core/
    theme/
      colors.dart         调色板 + 猫咪主题色池
      typography.dart     字体与文字层级
      shapes.dart         圆角、阴影
      motion.dart         四条曲线 + 四档时长
      app_theme.dart      组装 ThemeData（浅色 / 深色）
    widgets/
      wheel_picker.dart       滚筒轮盘
      cream_card.dart         磁贴 / 卡片外壳
      capsule_button.dart     胶囊按钮（含保存变形动画）
      chip_row.dart           历史芯片行
      paw_particles.dart      猫爪粒子
      animated_number.dart    逐位滚动数字
      empty_state.dart
    utils/
      date_x.dart          日期格式化、「3 天前」
      haptics.dart
  data/
    db/
      database.dart        Drift 表定义 + migration
      daos/
    models/
      cat.dart
      record.dart
      record_type.dart     16 种类型的枚举 + 元数据
      tile.dart
      reminder_rule.dart
    repositories/          cat / record / tile / reminder —— 唯一写入口
    photo/
      photo_store.dart     压缩、存取、孤儿清理
  features/
    home/
      home_page.dart
      widgets/
        cat_switcher.dart
        tile_grid.dart
        tiles/             countdown / value / elapsed 三种磁贴变体
        edit_mode.dart
    drawer/
      category_drawer.dart
    record/
      record_sheet.dart    统一壳
      forms/               6 个表单 widget
    cat/
      cat_profile_page.dart
      cat_editor_page.dart
      avatar_picker.dart
    detail/
      type_detail_page.dart
      weight_chart.dart    自绘曲线
    settings/
      settings_page.dart
  notification/
    notification_service.dart
    reminder_scheduler.dart
```

### 8.3 状态管理：Riverpod

选择理由：Drift 的 `Stream` 直接包成 `StreamProvider`，记录落库后磁贴自动收到新值并播放数字滚动动画，无需手动 refresh 或事件总线。另有编译期安全、自动 dispose、测试易于 override 的优势。

主要 provider：

- `catsProvider` —— 猫咪列表流
- `selectedCatIdProvider` —— 当前选中的猫
- `tilesProvider(catId)` —— 该猫的磁贴配置流
- `tileStateProvider(catId, type)` —— 单个磁贴的显示数据（最近记录 + 倒计时）
- `recordFormProvider` —— 记录弹窗的表单状态

### 8.4 依赖清单

不写死版本，实施时用 `flutter pub add` 解析最新稳定版。

```
drift + sqlite3_flutter_libs + path_provider + path
flutter_riverpod + riverpod_annotation
go_router
flutter_animate
image_picker + flutter_image_compress
flutter_local_notifications + timezone + permission_handler
uuid + intl + shared_preferences + collection

dev: drift_dev, build_runner, riverpod_generator, custom_lint, riverpod_lint
```

**两处刻意不引库**：

1. **头像裁剪自己写** —— `image_cropper` 需要配置 Android/iOS 原生，而本项目只需要圆形框内拖动缩放，自写更简单也更贴合视觉风格
2. **体重曲线自绘** —— 图表库的默认观感（网格线、刻度、tooltip）与本视觉体系冲突，改造 `fl_chart` 比用 `CustomPainter` 画一条带渐变填充的平滑曲线更费劲

---

## 9. 提醒机制

- **App 内**：首页顶部待办卡片，显示即将到期与已逾期项，逾期项带柔红呼吸动画
- **系统推送**：`flutter_local_notifications` + `timezone`，在 `到期日 - advanceDays` 当天 **09:00** 推送（推送时刻可在设置中调整）
- **权限**：首次开启提醒时申请通知权限；Android 13+ 需 `POST_NOTIFICATIONS`，精确定时需 `SCHEDULE_EXACT_ALARM`
- **国产 ROM 兜底**：检测到权限受限时，展示引导页说明如何在系统设置中允许自启动与通知，并明确告知「若系统限制后台，通知可能不准时」——不隐瞒这个限制
- **重排时机**：每次新增/修改/删除有周期的记录后，重新计算并重排该类型的通知

---

## 10. 测试策略

### 单元测试（必做）

- `RecordType` 元数据完整性：每种类型都具备必需字段
- 下次到期日计算，覆盖三个边界：无记录、已逾期、正好当天
- Repository 的 CRUD 与软删除行为
- 照片孤儿文件清理

### Widget 测试（关键路径）

- 滚筒选中值正确、触觉反馈被调用
- 磁贴按 `countdown` / `value` / `elapsed` 三种样式渲染正确摘要
- 编辑态拖拽后 `sortOrder` 正确持久化
- 记录弹窗保存后数据正确入库

### 不做

**golden 测试** —— 满屏动画会导致快照持续飘红，维护成本压过收益。

---

## 11. 里程碑

| # | 里程碑 | 内容 |
|---|---|---|
| 1 | 地基 | 主题系统、数据库、`RecordType` 元数据、Repository 层 |
| 2 | 首页骨架 | 猫咪切换、磁贴网格渲染 |
| 3 | 录入闭环 | 抽屉 + 记录弹窗 + 滚筒 + 保存回流 |
| 4 | 编辑态 | 拖拽排序、增删、尺寸切换 |
| 5 | 档案与详情 | 猫咪编辑、体重曲线、历史列表 |
| 6 | 提醒 | 周期规则 + 本地通知 + 权限引导 |
| 7 | 动画打磨 | 31 项动画逐一落实 + 帧率验证 |
| 8 | 收尾 | 设置、导出导入、深色模式、空状态 |

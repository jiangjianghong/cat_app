# 计划 1 · 地基与首页骨架

> **For agentic workers:** 用 superpowers:executing-plans 逐任务执行。步骤用 `- [ ]` 追踪。

**Goal:** 让 App 能启动、切换猫咪、并用真实数据库计算出的状态渲染首页磁贴。

**Architecture:** Drift（SQLite）做本地存储，所有写操作经 Repository 单一入口；`RecordType` 枚举携带元数据，把 16 种记录类型的复杂度收敛到一处；磁贴显示状态由一个纯函数 `computeTileState` 计算，可完全脱离 UI 单元测试；Riverpod 手写 provider（不引代码生成器，避免与 drift_dev 抢 build_runner）。

**Tech Stack:** Flutter 3.44 / Dart 3.12 · drift + drift_flutter · flutter_riverpod 3 · flutter_animate · uuid · collection

**对应 spec:** `docs/superpowers/specs/2026-07-31-cat-app-design.md` 里程碑 1–2

---

## 两个已确认的技术事实

1. **用 `drift_flutter` 而非 `sqlite3_flutter_libs`** —— Drift 官方当前推荐，`driftDatabase(name:)` 一行解决路径与原生库
2. **`Records` 表必须加 `@DataClassName('CatRecord')`** —— 否则生成的 `Record` 类与 Dart 3 内置记录类型冲突，全项目编译失败

---

## 文件结构

```
lib/
  core/theme/     colors.dart · motion.dart · shapes.dart · app_theme.dart
  core/utils/     date_x.dart
  data/db/        database.dart(+.g.dart)
  data/models/    record_type.dart · tile_state.dart
  data/repositories/  cat_repository.dart · record_repository.dart
                      tile_repository.dart · reminder_repository.dart
  data/providers.dart
  features/home/  home_page.dart
                  widgets/cat_switcher.dart · tile_grid.dart
                  widgets/tiles/tile_card.dart · tile_content.dart
  app/app.dart
  main.dart
test/
  helpers/test_db.dart
  core/date_x_test.dart · core/colors_test.dart
  data/record_type_test.dart · data/tile_state_test.dart
  data/cat_repository_test.dart · data/record_repository_test.dart
  data/tile_repository_test.dart
  features/tile_card_test.dart
```

---

## 任务清单

### Task 1 · 依赖与 lint
- [ ] 加依赖：`drift drift_flutter path_provider flutter_riverpod flutter_animate uuid collection intl`；dev：`drift_dev build_runner`
- [ ] 收紧 `analysis_options.yaml`
- [ ] `flutter analyze` 通过 → 提交

### Task 2 · 调色板与动效常量
- [ ] 测试：`catThemePalette` 长度 6；`catThemeColor(6) == catThemeColor(0)`；负索引不抛异常；深浅两套长度一致
- [ ] 实现 `colors.dart`（`CreamPalette.light/dark` + 6 色猫咪色池 + `catThemeColor`）
- [ ] 实现 `motion.dart`（`AppCurves` 四曲线 + `AppDurations` 五档）与 `shapes.dart`
- [ ] 测试通过 → 提交

### Task 3 · 自然日工具（TDD）
- [ ] 测试：同日不同时刻→0；**23:59→次日00:01 必须为 1**（`difference().inDays` 在此处会错）；跨月；反向为负；`formatElapsed` 今天/昨天/前天/N天前；`formatCountdown` 逾期/今天到期/明天/还有N天
- [ ] 实现 `startOfDay` / `daysBetween`（用 `inHours/24` 取整以抵消 DST）/ `formatElapsed` / `formatCountdown`
- [ ] 测试通过 → 提交

### Task 4 · RecordType 元数据（TDD）
- [ ] 测试不变式：共 16 个；分类计数 2/5/5/4；表单归并 numeric2/chips5/segmented1/timeOnly6/narrative1/composite1；`numeric` 表单必有 `NumericSpec` 且其他表单必无；`defaultReminderEnabled` 为真者必有 `defaultIntervalDays`；`display == value` 者必为 numeric 表单
- [ ] 实现 `RecordCategory` / `RecordFormKind` / `TileDisplayKind` / `NumericSpec` / `RecordType`（16 值）
- [ ] 测试通过 → 提交

### Task 5 · Drift 表与数据库
- [ ] 写 `database.dart`：`SyncColumns` mixin（createdAt/updatedAt/deletedAt）+ 四张表 + `@DataClassName('CatRecord')` + 部分唯一索引（`WHERE deleted_at IS NULL`）+ 外键 PRAGMA
- [ ] `dart run build_runner build --delete-conflicting-outputs`
- [ ] 写 `test/helpers/test_db.dart`（内存库 + `closeStreamsSynchronously: true`）
- [ ] **Smoke test 验证 Windows 上能跑 Drift**：建表、插入、查回。失败则加 `sqlite3` dev 依赖并按提示补 DLL
- [ ] 通过 → 提交

### Task 6 · CatRepository（TDD）
- [ ] 测试：`create` 后 `watchAll` 能查到；**创建猫时自动建 4 块默认磁贴**（体重 wide / 体内驱虫 / 洗澡 / 疫苗）**与全部默认提醒规则**（洗澡、换猫砂 enabled=false）；软删除后不在 `watchAll` 里
- [ ] 实现（构造注入 `DateTime Function() now` 以便测试可控）
- [ ] 通过 → 提交

### Task 7 · Record / Reminder Repository（TDD）
- [ ] 测试：`watchRecent` 按 occurredAt 降序、limit 生效、排除软删除；`watchRule` 取到规则；`upsert` 更新已有规则而非插重复
- [ ] 实现两个 Repository
- [ ] 通过 → 提交

### Task 8 · TileRepository（TDD）
- [ ] 测试：`watchForCat` 按 sortOrder 升序；`add` 重复类型被唯一索引拒绝；`remove` 走软删除；**`add` 后再 `add` 同类型不报错（复活软删除行）**
- [ ] 实现
- [ ] 通过 → 提交

### Task 9 · computeTileState 纯函数（TDD，核心）
- [ ] 测试全部分支：无记录→`TileEmpty`；数值型→`TileValue` 含 delta（仅一条时 delta 为 null）；排期型 rule 为 null 或 disabled→`TileElapsed`；enabled→`TileCountdown`；**三个边界：正好到期日→daysRemaining 0；逾期→负数且 progress 钳制 1.0；刚记录完→progress 0**
- [ ] 实现 `sealed class TileState` 四个子类 + `computeTileState`
- [ ] 通过 → 提交

### Task 10 · 主题组装
- [ ] `app_theme.dart`：由 `CreamPalette` + 猫咪主题色生成 `ThemeData`（浅/深），暖棕双层阴影，无黑色阴影
- [ ] `flutter analyze` → 提交

### Task 11 · Providers 与开发种子
- [ ] `data/providers.dart`：database / 四个 repository / `catsProvider` / `selectedCatIdProvider` / `selectedCatProvider` / `tilesProvider` / `tileStateProvider`
- [ ] `SeedService`：库为空时插入示例猫「咕噜」+ 历史记录（**临时脚手架，计划 3 的引导页会替换**）
- [ ] 提交

### Task 12 · CreamCard 外壳
- [ ] Widget 测试：渲染 child、按下时缩放至 0.96
- [ ] 实现（圆角 24、暖棕双层阴影、按下弹簧回弹）
- [ ] 通过 → 提交

### Task 13 · 三种磁贴内容
- [ ] Widget 测试：`TileValue` 显示「4.2 kg」与「+0.1」；`TileCountdown` 显示「还有 3 天」；逾期显示「逾期 5 天」并用 overdue 色；`TileEmpty` 显示「还没记过」
- [ ] 实现 `TileContent`（按 sealed state 分支）+ 进度环 CustomPainter
- [ ] 通过 → 提交

### Task 14 · 磁贴网格
- [ ] 2 列网格，wide 占 2 格、small 占 1 格
- [ ] 错峰入场：每块延迟 40ms，`Y+24→0` + `scale .92→1` + 淡入
- [ ] 提交

### Task 15 · 猫咪切换器
- [ ] 顶部横向头像条，点击切换 `selectedCatIdProvider`
- [ ] 整页主题色 700ms 过渡（`TweenAnimationBuilder<Color>`）
- [ ] 提交

### Task 16 · 首页组装与验收
- [ ] `home_page.dart` 组装 + `app.dart` + `main.dart` 接 `ProviderScope`
- [ ] `flutter run -d windows` 手动验收：能看到猫、磁贴显示真实倒计时、切猫有色彩过渡
- [ ] `flutter test` 全绿 + `flutter analyze` 无警告 → 提交

---

## 验收标准

1. `flutter test` 全部通过
2. `flutter analyze` 零警告
3. `flutter run -d windows` 能启动，首页显示示例猫与 4 块磁贴
4. 磁贴上的倒计时/天数是由数据库记录**真实计算**出来的，不是硬编码
5. 切猫时整页主题色平滑过渡

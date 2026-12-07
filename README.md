# 猫咪档案 · cat_app

一个本地优先的 Flutter 猫咪日常与健康记录应用。首页通过猫咪头像切换和可定制磁贴提供快速录入，档案页集中展示资料、体重趋势和历史记录。界面以中文和奶油色视觉为主，Android 竖屏是主要目标，Windows 与 Chrome 用于开发预览。

截至 2026-12-01，里程碑 1–4 已完成；里程碑 5 的资料、档案、历史与统计，6 的提醒规则与通知通道，以及 8 的设置和备份功能已接入。本轮继续补齐里程碑 7 的启动、磁贴、抽屉、录入转场与氛围动画，并修复拖拽销毁回调和 Web 数据库静默内存降级问题。**发布与真机验收仍进行中**，实现接入不等于一期全部完成。具体范围和真实验证结果见 [项目进度](docs/PROJECT_STATUS.md)，31 项逐条证据见 [动画审计](docs/ANIMATION_AUDIT.md)。

## 当前功能

- 16 种记录、6 类表单：数值滚筒、历史芯片、分段选择、时间打卡、日记和异常记录；支持时间、备注与照片，保存后自动更新首页。
- 每只猫独立的首页磁贴布局：长按进入编辑态，拖拽排序、移除、small/wide 尺寸切换，容量上限 8 格。
- 创建和编辑猫咪资料，选择六色主题，拖动缩放头像并输出 512×512 JPEG；正式启动不再自动生成示例猫。
- 档案页展示资料、30 天／90 天／全部体重趋势，以及按本地月份和日期分组的历史时间线。
- 16 类单类型历史与统计：数值趋势、最近 12 个自然月的次数、平均间隔，以及疫苗／异常／心情分布；记录详情和照片可只读查看。
- 删除猫咪时确认关联记录数量，事务化软删除关联数据，清理头像与记录照片；启动时执行孤儿照片清理。
- 提醒页按猫咪配置周期、提前天数与启用状态，关闭规则保留配置；首页展示临近到期和逾期待办，点击直接录入。没有记录时提示先记录一次，不虚构到期日或安排系统通知。
- Android、iOS、macOS 已接入系统通知通道，启动只查询权限，用户点击后才申请；记录、规则和猫咪变化后重排，回到前台时刷新权限与日期。Windows 与 Web 仅提供应用内提醒；原生设备通知尚未完成真机验收。
- 首页设置入口打开 `/settings`，支持跟随系统／浅色／深色主题、减弱动画、系统通知总开关和本地通知时刻；设置持久化，读取或保存失败可重试。
- 设置页可导出含照片的 JSON 备份，导入前预览档案数量；导入始终建立新猫咪档案并保留现有资料，重复导入会创建重复档案。
- 动画包括逐位数字滚动、真实体重迷你趋势、切猫主题和整批数据过渡、磁贴飞行与编辑抖动、弹层容器变形、猫咪刷新／空态／提示；循环效果响应减弱动画和离屏 TickerMode。

系统通知默认安排在设备本地时间 09:00，可在设置中调整；Android 使用非精确调度，实际送达时间受系统调度影响。最多保留 60 条等待请求；已错过原提醒时间时安排在下一次尚未到达的本地设置时刻，不立即重复推送。通知点击进入对应猫咪的单类型历史页，调度失败时应用内待办仍可使用。关闭系统通知后会清理本功能的等待排期，清理不依赖数据库读取成功；平台取消失败时显示重试提示，现有系统通知仍可能送达。

## 设置与数据备份

设置通过 `SharedPreferences` 独立于业务数据库保存。仅在持久化成功后启用新设置，保存失败时继续使用之前的设置并提供重试。应用内减弱动画开关与系统减弱动画设置共同生效；浅色／深色选择应用于全局主题，视觉和设备适配仍待人工验收。

备份格式为 UTF-8 JSON，标识 `format: cat_app_backup`、`schemaVersion: 1`。包含所有未软删除的猫咪、记录、磁贴、提醒规则，以及被引用的头像和记录照片（base64）；设置偏好不包含在档案备份内。导入会验证版本、字段、关系、类型和照片，为所有行生成新 ID，并重映射外键与照片逻辑路径，在单个数据库事务中新增数据；失败时回滚新增行并尽力清理此次照片，不覆盖已有档案。缺少引用照片时明确报错。

默认上限为备份文件 64 MiB、1000 只猫、四表合计 100,000 行、1000 张照片；单张照片 8 MiB、照片合计 40 MiB、单张 1600 万像素且只接受单帧图片，每条记录最多 6 张照片。导入照片继续遵循应用现有的尺寸归一化与 JPEG 压缩策略。备份文件包含私人资料与照片，请妥善保存。

本机端通过文件对话框保存和选择 JSON。Web 导出只确认已将下载交给浏览器，不能确认文件已经落盘；请检查浏览器下载列表。Web 数据仍属于当前站点存储，导出不会自动建立云备份。

## 开发环境与运行

当前开发基线为 Flutter 3.44.8、Dart 3.12.2。先安装 Flutter 及对应平台工具链；Windows 桌面需要 Visual Studio 的 C++ 桌面开发工具，Android 需要 Android SDK。以下命令均在含 `pubspec.yaml` 的项目目录执行。

```sh
flutter doctor
flutter pub get
flutter devices
```

选择一个运行目标：

```sh
flutter run -d windows
flutter run -d chrome
flutter run -d DEVICE_ID
```

`DEVICE_ID` 替换为 `flutter devices` 列出的 Android 设备或模拟器 ID。新数据库首次启动会显示“创建第一只猫”；已有本地数据会保留。移动端可选相机或相册，桌面与 Web 使用文件／相册选择。

## 检查与构建

```sh
flutter analyze
flutter test
flutter build windows --debug
flutter build web
flutter build apk --debug
```

测试与各平台构建：**最终验收进行中**。真实结果将记录在 [项目进度](docs/PROJECT_STATUS.md)；这里的命令不代表本轮验收已经通过。Windows 上顺序执行 Flutter 测试和构建，避免多个进程争用 SQLite 的本机动态库。

仅在修改 Drift 表结构或需要重新生成代码时执行：

```sh
dart run build_runner build --delete-conflicting-outputs
```

本轮保留数据库 schema v1、现有四张表与索引，无数据库迁移。

## 依赖与 Web 资源

核心依赖为 Riverpod、Drift／SQLite、`go_router`、`image`、`image_picker`、`flutter_local_notifications`、`timezone`、`shared_preferences` 和 `file_picker`。依赖约束见 [pubspec.yaml](pubspec.yaml)，实际解析版本见 [pubspec.lock](pubspec.lock)。

里程碑 5 计划指定 `go_router 18.0.1`，当前工作区使用可用缓存中的 **17.5.0** 并固定版本。本轮导航按 17.5.0 的 API 实现；后续升级需要单独更新锁文件并回归导航。

Web 数据库通过 `DriftWebOptions` 加载 `web/sqlite3.wasm` 与 `web/drift_worker.js`。这两个文件随 Flutter Web 构建部署，与 `index.html` 保持同级；服务器应为 wasm 返回 `application/wasm`。worker 的可复现源码位于 `tool/drift_worker.dart`。资源来源、SHA-256 和重建方式见 [Web 数据库资源说明](web/README.md)。

Web 照片保存于浏览器 IndexedDB，本机端照片保存于应用文档目录；数据库仅保存逻辑相对路径。Web 数据保留在当前浏览器站点存储中，清理站点数据会清除本地档案与照片。

Web 必须具有可用的持久化浏览器存储。若 IndexedDB／OPFS 均不可用，应用会明确提示并阻止进入数据录入，避免内存数据库看似保存成功、刷新却丢失。部分内嵌预览浏览器不提供这些能力，应在支持本地存储的正常浏览器中使用。

## 项目结构与设计文档

| 路径 | 职责 |
|---|---|
| `lib/app/` | 应用主题入口与公共路由 |
| `lib/core/` | 配色、动效、通用控件与工具 |
| `lib/data/` | Drift 数据库、Repository、照片存储、模型与服务 |
| `lib/features/home/`、`drawer/`、`record/` | 首页磁贴、分类抽屉与记录录入 |
| `lib/features/cat/`、`detail/` | 猫咪资料、裁剪、档案、趋势与历史 |
| `lib/features/reminders/` | 规则配置、首页待办与通知状态／调度控制 |
| `lib/features/settings/` | 持久化设置、主题／动效／通知偏好与备份文件交互 |
| `test/` | 数据、服务、布局和 Widget 测试 |
| `docs/superpowers/` | 已批准的设计规格和实施计划 |

- [一期完整设计](docs/superpowers/specs/2026-07-31-cat-app-design.md)
- [里程碑 5 设计](docs/superpowers/specs/2026-09-08-milestone-5-cat-profile-history-design.md)
- [里程碑 5 实施计划](docs/superpowers/plans/2026-09-08-plan-4-cat-profile-history.md)

本轮历史记录仅提供新增和只读浏览；历史记录编辑／删除、删除猫咪后的恢复、医学判断、账号与云同步均不在当前范围内。

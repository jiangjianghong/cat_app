# 动画清单审查

审查日期：2026-12-01。依据 [一期设计第 6 节](superpowers/specs/2026-07-31-cat-app-design.md) 的 31 项动画，核对当前工作区源码与回归覆盖点。「已实现」表示代码已接入实际界面和数据路径，不代表 Android 真机手感、60/120 fps、能耗或视觉验收通过。「部分实现」表示仍缺少规格行为，或已有动画代码但实际触发路径尚不完整。

## 31 项代码核对

| # | 规格 | 状态 | 当前代码证据与边界 |
|---:|---|---|---|
| 1 | 三枚启动爪印错峰盖下，随机 ±8°，整体缩放淡出 | 已实现 | `lib/app/app.dart` 接入 `StartupReveal`；`lib/core/widgets/startup_reveal.dart` 一次生成三个随机角度，错峰盖印后整体放大淡出，约 900 ms。路由立即挂载，减弱动画直接揭幕。 |
| 2 | 磁贴延迟 40 ms，位移 24→0、缩放 0.92→1、淡入 | 已实现 | `lib/features/home/widgets/tile_grid.dart` 使用对应延迟、位移、缩放和淡入。包装层常驻，编辑态及重排不重新创建拖拽器。 |
| 3 | 头像从左依次弹入 | 已实现 | `lib/features/home/widgets/cat_switcher.dart` 按索引错峰淡入和缩放；减弱动画直接显示。 |
| 4 | 按下缩至 0.96，阴影收紧，弹簧回弹 | 已实现 | `lib/core/widgets/cream_card.dart` 按下至 0.96，阴影切至 pressed；抬起或取消用共享 `SpringSimulation` 回正。 |
| 5 | 进度环 0→目标，1.2 s easeOutCubic | 已实现 | `lib/core/widgets/progress_ring.dart` 将目标限制在 0–1，使用 1200 ms 和 `AppCurves.smooth`（easeOutCubic）绘制。 |
| 6 | 体重迷你折线逐段绘制、末端脉搏 | 已实现 | `lib/features/home/widgets/weight_sparkline.dart` 用 `PathMetric.extractPath` 按真实路径长度揭示折线，完成后端点脉搏；`tile_display_batch.dart` 独立查询最近 8 条体重，无记录不画，一条只画一个点。 |
| 7 | 逾期磁贴柔红光晕，1.6 s 循环 | 已实现 | `tile_card.dart` 的 `_OverdueTileGlow` 在逾期倒计时外绘制柔红阴影，1600 ms cosine 呼吸，仅光晕层重绘；待办行另用 `lib/core/widgets/overdue_pulse.dart` 背景呼吸。减弱动画和离屏停止循环，保留静态提醒。 |
| 8 | 数值变化逐位滚动 | 已实现 | `lib/core/widgets/rolling_text.dart` 按小数位对齐数字，处理位数、符号和中英文文本；`tile_content.dart` 的数值、差值、经过时间和倒计时已接入。首次显示真实值，后续变化滚动，语义只播报完整最终值。 |
| 9 | 长按前 0.3 s 轻微下压 | 已实现 | `lib/features/home/widgets/tile_card.dart` 原始指针监听驱动 300 ms、1.8 px 下压；超出触摸阈值、取消和抬手复位，不竞争滚动/拖拽识别器。旧卡片销毁后的指针回调有保护。 |
| 10 | 选中头像放大移向中心，其他淡出 | 已实现 | `cat_switcher.dart` 测量真实头像和头像条中心，700 ms 内将选中头像移至中心并放大，其他淡出后恢复；快速再次切换重新计算来源。 |
| 11 | 700 ms 主题渐变，背景、磁贴描边、进度环同步 | 已实现 | `lib/features/home/home_page.dart` 以唯一 700 ms `ColorTween` 驱动 accent，Scaffold 底色混合该色相，`tile_card.dart` 的描边、图标、进度环和光斑同步跟随；描边在 `CreamCard` 前景绘制，不叠加第二条隐式补间。 |
| 12 | 切猫磁贴数据整批滚到新值，保留数值状态 | 已实现 | `tile_display_batch.dart` 等布局、各类型记录/规则及体重历史全部就绪后发布同猫批次；网格按记录类型稳定复用子树，同批更新匹配数值。等待时保留布局、禁用交互、排除旧语义并显示切换/错误层，失败可重试。不同类型按真实布局增删。 |
| 13 | 漂浮背景光斑随猫换色 | 已实现 | `home_page.dart` 将插值 accent 传入 `lib/core/widgets/ambient_backdrop.dart`，同一光斑画层更新颜色。 |
| 14 | 抽屉跟手拖拽、把手/半屏/全屏弹簧吸附 | 已实现 | `lib/features/drawer/category_drawer.dart` 跟随拖动高度，按释放速度与最近档位选择目标，使用共享弹簧吸附；切猫和进入编辑态复位。 |
| 15 | 首页缩至 0.94、高斯模糊、变暗 | 已实现 | `lib/features/home/drawer_motion.dart` 以真实抽屉展开进度驱动缩放至 0.94、模糊至 4、遮罩至 0.10；只有一层 `ImageFiltered`，收起时禁用，缓存 child 有重绘边界。 |
| 16 | 抽屉分组与行错峰淡入 | 已实现 | `category_drawer.dart` 在原生 `TweenAnimationBuilder` 时间线上按 40 ms 错峰淡入和上移；关闭后随子树销毁，无延时 Future 遗留。 |
| 17 | 添加图标抛物线飞入空位、落位弹跳、邻居让位 | 已实现 | `lib/features/home/tile_motion.dart` 测量真实抽屉图标和磁贴槽位；写入成功后等待真实布局，必要时滚到槽位，飞入后目标弹跳揭示，邻居用 `SlotTransition` 让位。锚点缺失时跳过，不编造落点。 |
| 18 | 移除反向飞回抽屉 | 已实现 | 抽屉和编辑态移除都接入 `flyToDrawer`；目标为可见类型图标，否则为真实把手。切猫或目标失效清理飞行层；写入成功与动画效果分开处理。 |
| 19 | 从磁贴容器变形展开，圆角 24→32 | 已实现 | `TileCard` 传入真实来源矩形；`lib/features/record/record_sheet_motion.dart` 的 RenderBox 插值来源/面板矩形和顶角 24→32，同步绘制、命中测试和语义变换。抽屉打开没有来源磁贴，使用下方入口回退。 |
| 20 | 滚筒透视、距离衰减、每格触觉 | 已实现 | `lib/core/widgets/wheel_picker.dart` 保留 `diameterRatio: 1.6`、`perspective: 0.004`；按真实滚动距离将缩放从中心 1.25 连续衰减至相邻 0.9、外层 0.8，透明度 1→0.35，每格选择变化触发触觉并去重。中心放大效果已接入，但关闭原生 `useMagnifier`，与第 4.4 节的字面配置不同，详见下方边界。 |
| 21 | 切换记录类型时面板高度弹性变化 | 部分实现 | `RecordElasticSize` 提供 650 ms 弹性高度，`RecordSheet.didUpdateWidget` 支持类型重绑；当前固定类型路由按磁贴分别打开，没有原地类型变化路径，无法完整验证本条连续高度转场。原始产品流程也未要求弹窗内类型选择器，不据此增加新 UI。 |
| 22 | 自定义日期三列滚筒弹性推开，下方让位 | 已实现 | `lib/features/record/record_sheet.dart` 的年/月/日滚筒由 `RecordElasticSize` 和弹性位移/淡入展开；收起恢复高度，减弱动画绕过 `AnimatedSize` 直接布局。 |
| 23 | 收圆、打勾、缩回、数值滚动、15 枚爪印 | 已实现 | `record_sheet.dart` 提交前用 `TilePresentationLease` 保留来源猫已显示快照；写入成功后 160 ms 收圆/勾、240 ms 缩回，等待 `route.completed` 才释放。`tile_grid.dart` 等对应类型真实记录 revision 更新，再等待 `RollingText` 实际控制器完成（保存专用 240 ms），最后播放 260 ms 单画层 15 枚爪印，标称约 900 ms，不含写入/慢流等待。不变数字不虚构滚动；失败、取消、切猫、来源卸载及减弱动画会释放或中断等待，取消的呈现不出粒子。 |
| 24 | 全体 ±0.8° 抖动、随机相位 | 已实现 | `tile_grid.dart` 共享一个控制器，`tile_card.dart` 幅度 ±0.8°；每个 State 初始化时随机生成独立相位并在后续重建中保留，测试可显式注入相位。每块有重绘边界，减弱动画与离屏停止。 |
| 25 | 拖拽抬起 1.05、阴影加深、其他让位 | 已实现 | `tile_grid.dart` 真实长按 feedback 放大 1.05 并加深阴影，其他槽位和释放位置由 `slot_transition.dart` 的弹簧矩形插值衔接，仓库保存真实顺序。 |
| 26 | 删除缩小旋转离场 | 已实现 | `tile_card.dart` 先缩小旋转再移除，防重复点击，失败恢复可见；切猫后旧回调不影响新卡片。减弱动画直接完成视觉落位。 |
| 27 | 双击换尺寸、同排重排 | 已实现 | 编辑态双击调用仓库 `setSize`，真实尺寸参与布局，`SlotTransition` 补间槽位；容量不足或写入失败用猫爪提示。 |
| 28 | 下拉刷新猫咪伸懒腰 | 已实现 | `lib/core/widgets/cat_refresh_indicator.dart` 保留刷新阈值、取消与滚动语义，用单画层猫咪随下拉伸展，实际刷新才循环。首页刷新猫、布局、记录、规则、体重历史及提醒数据；编辑态关闭，失败显示提示。 |
| 29 | 真实空状态睡猫呼吸、Z 字飘出 | 已实现 | 首页无猫时使用 `lib/core/widgets/sleeping_cat_illustration.dart`，同一 Canvas 绘制腹部呼吸及浮动 Z，排除装饰语义，减弱动画显示静态猫。 |
| 30 | 猫爪胶囊从底部弹入，3 s 滑出 | 已实现 | `lib/core/widgets/paw_toast.dart` 使用弹簧入场、猫爪图标、3 s 到期和 240 ms 滑出；同 overlay 替换旧提示，网格/抽屉离开或切猫关闭句柄，来源 TickerMode 停用时清理，销毁释放 Timer 和控制器。 |
| 31 | 低透明度色斑 20 s 缓慢漂移 | 已实现 | `ambient_backdrop.dart` 单个 20 s 控制器驱动三个径向渐变色斑，明色/暗色透明度为 0.105/0.075，仅重绘独立画层。 |

当前代码覆盖：**30 项已实现、1 项部分实现、0 项未实现**。部分项为 #21；相近效果不能替代完整规格。

## 数据、生命周期与性能边界

- **真实趋势与批次。** 体重历史过滤已删除、空值、非有限值和非正体重，按真实发生时间绘制，不由当前值/差值伪造样本。切猫等布局、规则、记录与趋势齐备才一次展示；错误保留为错误，旧数据被状态层覆盖且不可交互或被读屏误报为新猫数据。
- **真实飞行与粒子来源。** 飞行起终点取已挂载 RenderBox 的真实变换矩形，过程中重新读取目标，等待布局有帧数上限，失败安全跳过。保存粒子只在成功返回且来源路由仍有效后创建；磁贴来源为打开时捕获的中心，抽屉无磁贴来源时明确回退至底部中心。
- **循环重绘隔离。** 光斑、趋势脉搏、磁贴/待办行呼吸、伸懒腰、睡猫和抖动均有 `RepaintBoundary`。光斑、趋势、睡猫、刷新和粒子主要由 `CustomPainter(repaint: ...)` 更新；抖动共用一个控制器，各磁贴独立边界。边界是代码上的限制，实际 raster/UI 成本仍需真机测量。
- **减弱动画。** `CatApp` 合并系统 `disableAnimations` 与设置开关；启动、数字、折线、飞行、变形和粒子等落到最终状态或跳过装饰。滚筒继续响应直接滚动。槽位重排仍保留 120 ms 无过冲短位移，不能描述为所有动画均零时长。
- **TickerMode 与清理。** 光斑、体重脉搏、磁贴文字/光晕、刷新、抖动、睡猫和待办行呼吸均显式停止离屏循环；数字和飞行落到最终值或清理 overlay；保存粒子监听来源路由和 TickerMode，Toast 监听来源并清理。恢复页面时由依赖变化按当前状态继续，销毁释放控制器、监听和计时器。
- **性能预算差异。** 抽屉使用单层 `ImageFiltered` 过滤首页缓存子树，并非字面 `BackdropFilter`，收起禁用。二维网格使用稳定 key 的 `Stack` + `SlotTransition`，没有采用第 7 节指定的 `AnimatedList`；它保留状态并动画让位，但仍需 Android 性能测量支持该取舍。15 枚粒子由一个 painter 绘制。
- **滚筒绘制差异。** 第 4.4 节要求 `useMagnifier: true`、`magnification: 1.25`；当前关闭原生放大镜，改由每项 `Transform.scale` 实现同等中心 1.25 倍放大并保持单次圆柱透视绘制，避免中心项在额外裁剪绘制层中丢失。`test/core/wheel_picker_haptics_test.dart` 覆盖距离中间态、1.25/0.9/0.8 缩放及选中 4/0 在首次和循环滚动后的中心文字像素可见性；这属于行为等效实现，不能描述为原生放大镜配置一致。

## 自动化证据与待验收

回归覆盖位于 `test/core/home_motion_test.dart`、`test/core/wheel_picker_haptics_test.dart`、`test/features/tile_motion_test.dart`、`test/features/drawer_tile_motion_test.dart`、`test/features/record_sheet_submission_test.dart`、`test/features/tile_presentation_test.dart`、`test/features/record_save_presentation_test.dart`、`test/features/cat_switcher_test.dart` 及已有编辑态测试，包括真实来源/路径、数字语义和跨位数、批次就绪与错误、取消/卸载、快速切猫、真实长按拖拽、重复保存、减弱动画及部分离屏处理。保存链集成回归覆盖早到/晚到记录流、弹层退出前保留旧值、真实数字滚动结束后出爪印、保存失败与取消、数字不变、来源磁贴滚动中被移除和中途开启减弱动画。这里记录覆盖范围；**最终运行结果、测试数量、analyze 和构建结果以 [PROJECT_STATUS.md](PROJECT_STATUS.md) 的最终验收记录为准**，不沿用旧测试总数。

Web 实际数据库持久化测试两次停在浏览器 suite loading，未进入用例即中断，不能计为通过；关闭并重开后的真实持久化仍待验收。当前浏览器预览环境缺少持久存储能力，拒绝及提示路径的验收也不能代替持久化成功证据。

里程碑 7 尚未完成验收。除表中代码差距外，还需在目标 Android 设备检查连续转场、滚动/长按/拖拽、滚筒触觉、快速切猫与抽屉取消、前后台和路由返回、系统/设置减弱动画、大字体及明暗主题。60 fps 与高刷 120 fps 必须以 profile 帧时间记录验证，包含模糊、拖拽及多个循环同时运行；当前没有相应真机帧率或手感通过证据。

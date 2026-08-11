import 'package:flutter/material.dart';

/// 记录类型的分类分组，决定抽屉里的分节顺序。
enum RecordCategory {
  body('身体数据'),
  medical('健康医疗'),
  grooming('日常护理'),
  daily('生活日常');

  const RecordCategory(this.label);

  final String label;
}

/// 记录弹窗使用的表单形态。
///
/// 16 种记录类型归并为 6 种表单，意味着只需要写 6 个 body widget 而非 16 个。
/// 新增记录类型时若能复用已有形态，UI 层零改动。
enum RecordFormKind {
  /// 双列滚筒（整数 · 小数）。体重、体温。
  numeric,

  /// 历史芯片一点即选 + 可新增。驱虫药名、猫粮牌子、医院名。
  chips,

  /// 分段选择。疫苗种类。
  segmented,

  /// 无主控件，只有时间行——弹窗很矮，一眼保存。
  timeOnly,

  /// 心情 + 多行文本 + 多图。日记。
  narrative,

  /// 分段 + 描述 + 照片默认展开。异常记录。
  composite,
}

/// 磁贴的展示样式。
enum TileDisplayKind {
  /// 显示当前数值与趋势。固定形态，不随提醒规则变化。
  value,

  /// 显示倒计时环或「N 天前」——具体是哪个由该猫该类型的提醒规则
  /// `enabled` 在运行时决定，不在类型元数据里写死。
  schedule,
}

/// 数值型记录的取值范围、单位与步长。
@immutable
class NumericSpec {
  const NumericSpec({
    required this.min,
    required this.max,
    required this.unit,
    this.step = 0.1,
  });

  final double min;
  final double max;
  final String unit;

  /// 滚筒每格的增量。
  final double step;
}

/// 16 种记录类型及其元数据。
///
/// **这是整个工程复杂度的收敛点。** 新增一种记录类型 = 新增一个枚举值，
/// 磁贴、抽屉、记录弹窗、提醒调度全部自动适配，无需改动 UI 代码。
/// 反之，若把类型差异散落成各处的 switch，改动成本会随类型数线性增长。
enum RecordType {
  // ── 身体数据 ──────────────────────────────
  weight(
    label: '体重',
    icon: Icons.monitor_weight_outlined,
    category: RecordCategory.body,
    form: RecordFormKind.numeric,
    display: TileDisplayKind.value,
    numeric: NumericSpec(min: 0.5, max: 15.0, unit: 'kg'),
  ),
  temperature(
    label: '体温',
    icon: Icons.thermostat,
    category: RecordCategory.body,
    form: RecordFormKind.numeric,
    display: TileDisplayKind.value,
    numeric: NumericSpec(min: 35.0, max: 42.0, unit: '℃'),
  ),

  // ── 健康医疗 ──────────────────────────────
  dewormInternal(
    label: '体内驱虫',
    icon: Icons.medication_outlined,
    category: RecordCategory.medical,
    form: RecordFormKind.chips,
    display: TileDisplayKind.schedule,
    defaultIntervalDays: 90,
    defaultReminderEnabled: true,
  ),
  dewormExternal(
    label: '体外驱虫',
    icon: Icons.pest_control_outlined,
    category: RecordCategory.medical,
    form: RecordFormKind.chips,
    display: TileDisplayKind.schedule,
    defaultIntervalDays: 30,
    defaultReminderEnabled: true,
  ),
  vaccine(
    label: '疫苗',
    icon: Icons.vaccines_outlined,
    category: RecordCategory.medical,
    form: RecordFormKind.segmented,
    display: TileDisplayKind.schedule,
    defaultIntervalDays: 365,
    defaultReminderEnabled: true,
  ),
  checkup(
    label: '体检',
    icon: Icons.local_hospital_outlined,
    category: RecordCategory.medical,
    form: RecordFormKind.chips,
    display: TileDisplayKind.schedule,
    defaultIntervalDays: 180,
    defaultReminderEnabled: true,
  ),
  medication(
    label: '用药',
    icon: Icons.medical_services_outlined,
    category: RecordCategory.medical,
    form: RecordFormKind.chips,
    display: TileDisplayKind.schedule,
  ),

  // ── 日常护理 ──────────────────────────────
  bath(
    label: '洗澡',
    icon: Icons.shower_outlined,
    category: RecordCategory.grooming,
    form: RecordFormKind.timeOnly,
    display: TileDisplayKind.schedule,
    // 有周期概念但默认不提醒——洗澡频率因猫而异，不该替用户决定。
    defaultIntervalDays: 30,
  ),
  nailTrim(
    label: '剪指甲',
    icon: Icons.content_cut,
    category: RecordCategory.grooming,
    form: RecordFormKind.timeOnly,
    display: TileDisplayKind.schedule,
    defaultIntervalDays: 14,
    defaultReminderEnabled: true,
  ),
  brushing(
    label: '梳毛',
    icon: Icons.brush_outlined,
    category: RecordCategory.grooming,
    form: RecordFormKind.timeOnly,
    display: TileDisplayKind.schedule,
  ),
  toothBrushing(
    label: '刷牙',
    icon: Icons.cleaning_services_outlined,
    category: RecordCategory.grooming,
    form: RecordFormKind.timeOnly,
    display: TileDisplayKind.schedule,
  ),
  earCleaning(
    label: '清耳',
    icon: Icons.hearing_outlined,
    category: RecordCategory.grooming,
    form: RecordFormKind.timeOnly,
    display: TileDisplayKind.schedule,
  ),

  // ── 生活日常 ──────────────────────────────
  foodChange(
    label: '换粮',
    icon: Icons.restaurant_outlined,
    category: RecordCategory.daily,
    form: RecordFormKind.chips,
    display: TileDisplayKind.schedule,
  ),
  litterChange(
    label: '换猫砂',
    icon: Icons.grain_outlined,
    category: RecordCategory.daily,
    form: RecordFormKind.timeOnly,
    display: TileDisplayKind.schedule,
    defaultIntervalDays: 7,
  ),
  anomaly(
    label: '异常记录',
    icon: Icons.warning_amber_outlined,
    category: RecordCategory.daily,
    form: RecordFormKind.composite,
    display: TileDisplayKind.schedule,
  ),
  diary(
    label: '日记',
    icon: Icons.auto_stories_outlined,
    category: RecordCategory.daily,
    form: RecordFormKind.narrative,
    display: TileDisplayKind.schedule,
  );

  const RecordType({
    required this.label,
    required this.icon,
    required this.category,
    required this.form,
    required this.display,
    this.numeric,
    this.defaultIntervalDays,
    this.defaultReminderEnabled = false,
  });

  final String label;
  final IconData icon;
  final RecordCategory category;
  final RecordFormKind form;
  final TileDisplayKind display;

  /// 仅 [RecordFormKind.numeric] 类型有值。
  final NumericSpec? numeric;

  /// 新建猫时写入 `reminder_rules` 的默认周期；null 表示该类型没有周期概念。
  final int? defaultIntervalDays;

  /// 新建猫时该类型的提醒是否默认开启。
  final bool defaultReminderEnabled;

  /// 该类型是否有「下次到期」的概念。
  bool get hasSchedule => defaultIntervalDays != null;

  /// 存进数据库 `records.type` / `tiles.record_type` 的字符串。
  ///
  /// 用枚举名而非序号：将来调整枚举声明顺序不会让已有数据错位。
  String get storageKey => name;

  /// 按分类分组，供抽屉分节渲染。组内顺序即枚举声明顺序。
  static Map<RecordCategory, List<RecordType>> get grouped {
    final Map<RecordCategory, List<RecordType>> map =
        <RecordCategory, List<RecordType>>{
      for (final RecordCategory c in RecordCategory.values) c: <RecordType>[],
    };
    for (final RecordType t in values) {
      map[t.category]!.add(t);
    }
    return map;
  }

  /// 从数据库字符串还原类型。
  ///
  /// 未知 key 返回 null 而非抛异常——数据库里可能残留旧版本写入的类型，
  /// 或将来从云端同步下来本版本还不认识的类型。一条坏数据不该让首页崩掉，
  /// 调用方负责跳过 null。
  static RecordType? fromStorageKey(String key) => values.asNameMap()[key];
}

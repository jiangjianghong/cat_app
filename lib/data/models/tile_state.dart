import '../../core/utils/date_x.dart';
import '../db/database.dart';
import '../models/record_type.dart';

/// 磁贴要显示的内容。
///
/// 用 sealed 类而非「一堆可空字段的大对象」：UI 层 switch 时编译器会强制
/// 穷尽所有分支，将来新增状态不会漏掉某个磁贴变体。
sealed class TileState {
  const TileState();
}

/// 该类型还没有任何记录。显示「还没记过 · 点击添加」，不编造假倒计时。
final class TileEmpty extends TileState {
  const TileEmpty();
}

/// 数值型：当前值与相对上一条的变化。
final class TileValue extends TileState {
  const TileValue({
    required this.value,
    required this.unit,
    required this.occurredAt,
    this.delta,
  });

  final double value;
  final String unit;
  final DateTime occurredAt;

  /// 与上一条记录的差值；只有一条记录时为 null（没有可比对象）。
  final double? delta;
}

/// 排期型且未启用提醒：只说距上次多久。
final class TileElapsed extends TileState {
  const TileElapsed({required this.daysSince, required this.occurredAt});

  final int daysSince;
  final DateTime occurredAt;
}

/// 排期型且已启用提醒：倒计时与周期进度。
final class TileCountdown extends TileState {
  const TileCountdown({
    required this.daysRemaining,
    required this.progress,
    required this.dueAt,
  });

  /// 剩余自然日，负数表示已逾期。
  final int daysRemaining;

  /// 周期进度 0.0–1.0，供进度环使用；逾期时钳制为 1.0。
  final double progress;

  final DateTime dueAt;

  bool get isOverdue => daysRemaining < 0;
}

/// 由记录与提醒规则算出磁贴该显示什么。
///
/// 纯函数：不碰数据库、不读系统时钟（[now] 由调用方传入）。磁贴的全部显示
/// 决策集中在这里，可以脱离 UI 完整测试；UI 层只负责把 sealed 状态画成像素。
///
/// [records] 必须已按 `occurredAt` **降序**排列且不含软删除行——
/// `RecordRepository.watchRecent` 保证了这一点。
///
/// `countdown` 与 `elapsed` 的选择在这里**运行时**决定，而不是写死在类型元数据里：
/// 洗澡默认显示「12 天前」，用户在设置里开启周期后，同一块磁贴自动变成倒计时环。
TileState computeTileState({
  required RecordType type,
  required List<CatRecord> records,
  required ReminderRule? rule,
  required DateTime now,
}) {
  if (records.isEmpty) return const TileEmpty();

  final DateTime localNow = now.toLocal();
  final CatRecord latest = records.first;
  final DateTime latestAt = DateTime.fromMillisecondsSinceEpoch(
    latest.occurredAt,
  );

  if (type.display == TileDisplayKind.value) {
    final double? current = latest.numValue;
    // 数值型却没有数值或非有限浮点，说明是脏数据（旧版本或同步下来的异常行）。
    // 退回空态而不是显示 0 kg 或 NaN——后者会让用户以为猫瘦没了。
    if (current == null || !current.isFinite) return const TileEmpty();

    final double? rawPrevious = records.length > 1 ? records[1].numValue : null;
    final double? previous = rawPrevious != null && rawPrevious.isFinite
        ? rawPrevious
        : null;
    return TileValue(
      value: current,
      unit: type.numeric?.unit ?? '',
      occurredAt: latestAt,
      delta: previous == null ? null : current - previous,
    );
  }

  if (rule == null || !rule.enabled || rule.intervalDays < 1) {
    return TileElapsed(
      daysSince: daysBetween(latestAt, localNow),
      occurredAt: latestAt,
    );
  }

  final DateTime dueAt = DateTime(
    latestAt.year,
    latestAt.month,
    latestAt.day + rule.intervalDays,
  );
  final int elapsed = daysBetween(latestAt, localNow);

  return TileCountdown(
    daysRemaining: daysBetween(localNow, dueAt),
    progress: (elapsed / rule.intervalDays).clamp(0.0, 1.0).toDouble(),
    dueAt: dueAt,
  );
}

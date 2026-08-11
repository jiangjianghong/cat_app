/// 把 [dt] 归一到当天零点，用于按自然日比较。
DateTime startOfDay(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

/// [from] 到 [to] 相差几个**自然日**。同一天返回 0，明天返回 1，昨天返回 -1。
///
/// 不能直接用 `to.difference(from).inDays`——那算的是 24 小时的整数倍：
/// 23:59 到次日 00:01 只差 2 分钟会返回 0，但自然日差实际是 1。
///
/// 归一到零点后仍用 `inHours / 24` 取整而非 `inDays`，是为了抵消夏令时
/// 造成的 ±1 小时偏移（那天只有 23 或 25 小时，`inDays` 会少算一天）。
/// 中国大陆无夏令时，但这样写成本为零且在任何时区都正确。
int daysBetween(DateTime from, DateTime to) {
  final Duration diff = startOfDay(to).difference(startOfDay(from));
  return (diff.inHours / 24).round();
}

/// 把过去的时间格式化成中文相对描述。
///
/// 未来时间统一按「今天」处理——磁贴上不该出现「-1 天前」这种东西。
String formatElapsed(DateTime past, DateTime now) {
  final int days = daysBetween(past, now);
  if (days <= 0) return '今天';
  if (days == 1) return '昨天';
  if (days == 2) return '前天';
  return '$days 天前';
}

/// 把剩余自然日格式化成中文倒计时。[daysRemaining] 为负表示已逾期。
String formatCountdown(int daysRemaining) {
  if (daysRemaining < 0) return '逾期 ${-daysRemaining} 天';
  if (daysRemaining == 0) return '今天到期';
  if (daysRemaining == 1) return '明天';
  return '还有 $daysRemaining 天';
}

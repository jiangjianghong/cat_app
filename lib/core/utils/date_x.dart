/// 把 [dt] 归一到设备本地时区的当天零点，用于按自然日比较。
DateTime startOfDay(DateTime dt) {
  final DateTime local = dt.toLocal();
  return DateTime(local.year, local.month, local.day);
}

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

/// 把相差的自然日数格式化成中文相对描述。
///
/// 未来时间（负数）统一按「今天」处理——磁贴上不该出现「-1 天前」这种东西。
String formatElapsedDays(int days) {
  if (days <= 0) return '今天';
  if (days == 1) return '昨天';
  if (days == 2) return '前天';
  return '$days 天前';
}

/// 把过去的时间格式化成中文相对描述。
String formatElapsed(DateTime past, DateTime now) =>
    formatElapsedDays(daysBetween(past, now));

/// 把剩余自然日格式化成中文倒计时。[daysRemaining] 为负表示已逾期。
String formatCountdown(int daysRemaining) {
  if (daysRemaining < 0) return '逾期 ${-daysRemaining} 天';
  if (daysRemaining == 0) return '今天到期';
  if (daysRemaining == 1) return '明天';
  return '还有 $daysRemaining 天';
}

/// 按自然日与自然月格式化猫咪年龄。
///
/// 不满 1 个月的幼猫按天显示，避免显示尴尬的「0 个月」。
String formatCatAge(DateTime birthday, DateTime now) {
  final DateTime localBirthday = startOfDay(birthday);
  final DateTime localNow = startOfDay(now);
  final int totalDays = daysBetween(localBirthday, localNow);
  if (totalDays < 0) return '生日尚未到来';
  int months =
      (localNow.year - localBirthday.year) * 12 +
      localNow.month -
      localBirthday.month;
  if (localNow.day < localBirthday.day) months--;
  if (months < 1) {
    return totalDays == 0 ? '今天出生' : '$totalDays 天';
  }
  final int years = months ~/ 12;
  final int rest = months % 12;
  if (years == 0) return '$rest 个月';
  if (rest == 0) return '$years 岁';
  return '$years 岁 $rest 个月';
}

/// 按领养/到家日期计算相伴文案（含到家当天为第 1 天）。
String? formatCompanionshipDays(DateTime adoptedAt, DateTime now) {
  final int elapsed = daysBetween(adoptedAt, now);
  if (elapsed < 0) return null;
  return '相伴 ${elapsed + 1} 天';
}

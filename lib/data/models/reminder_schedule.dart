import '../../core/utils/date_x.dart';
import 'record_type.dart';

/// 一条已启用规则和它最近一次有效记录的调度快照。
///
/// Repository 在数据库中筛选规则和记录；日期计算保持纯函数，调用方注入时钟。
class ReminderScheduleEntry {
  const ReminderScheduleEntry({
    required this.catId,
    required this.catName,
    required this.ruleId,
    required this.type,
    required this.intervalDays,
    required this.advanceDays,
    this.latestOccurredAt,
    this.latestRecordId,
  });

  final String catId;
  final String catName;
  final String ruleId;
  final RecordType type;
  final int intervalDays;
  final int advanceDays;
  final DateTime? latestOccurredAt;
  final String? latestRecordId;

  bool get isValid =>
      type.display == TileDisplayKind.schedule &&
      intervalDays >= 1 &&
      intervalDays <= 3650 &&
      advanceDays >= 0 &&
      advanceDays <= intervalDays;

  /// 到期日的本地零点；从未记录过时不编造到期日期。
  DateTime? get dueAt {
    if (!isValid) return null;
    final DateTime? latest = latestOccurredAt?.toLocal();
    if (latest == null) return null;
    return DateTime(latest.year, latest.month, latest.day + intervalDays);
  }

  int? daysRemaining(DateTime now) {
    final DateTime? due = dueAt;
    return due == null ? null : daysBetween(now.toLocal(), due);
  }

  /// 提前提醒范围内、到期当天和已逾期的记录都进入待办。
  bool isActionable(DateTime now) {
    final int? remaining = daysRemaining(now);
    return remaining != null && remaining <= advanceDays;
  }

  /// 下一次通知的本地时刻，始终晚于 [now]。
  ///
  /// 已错过原提醒日时改用今天的指定时刻；该时刻也已过则顺延一天，
  /// 防止每次重排都立即重复推送。用日历构造跨日，避免夏令时偏移。
  DateTime? notificationAt(DateTime now, {int hour = 9, int minute = 0}) {
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    final DateTime? due = dueAt;
    if (due == null) return null;

    final DateTime localNow = now.toLocal();
    final DateTime planned = DateTime(
      due.year,
      due.month,
      due.day - advanceDays,
      hour,
      minute,
    );
    if (planned.isAfter(localNow)) return planned;

    final DateTime today = DateTime(
      localNow.year,
      localNow.month,
      localNow.day,
      hour,
      minute,
    );
    if (today.isAfter(localNow)) return today;
    return DateTime(
      localNow.year,
      localNow.month,
      localNow.day + 1,
      hour,
      minute,
    );
  }
}

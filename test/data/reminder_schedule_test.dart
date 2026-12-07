import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/models/reminder_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ReminderScheduleEntry entry({
    DateTime? latest,
    int intervalDays = 30,
    int advanceDays = 3,
    RecordType type = RecordType.dewormExternal,
  }) {
    return ReminderScheduleEntry(
      catId: 'cat',
      catName: '咕噜',
      ruleId: 'rule',
      type: type,
      intervalDays: intervalDays,
      advanceDays: advanceDays,
      latestOccurredAt: latest,
    );
  }

  group('自然日到期与待办', () {
    test('没有记录时没有到期日、待办和通知', () {
      final ReminderScheduleEntry schedule = entry();
      final DateTime now = DateTime(2026, 11, 30);
      expect(schedule.dueAt, isNull);
      expect(schedule.daysRemaining(now), isNull);
      expect(schedule.isActionable(now), isFalse);
      expect(schedule.notificationAt(now), isNull);
    });

    test('记录时分不影响到期日，到期当天剩余为零', () {
      final ReminderScheduleEntry schedule = entry(
        latest: DateTime(2026, 11, 1, 23, 59),
      );
      expect(schedule.dueAt, DateTime(2026, 12, 1));
      expect(schedule.daysRemaining(DateTime(2026, 12, 1, 0, 1)), 0);
      expect(schedule.daysRemaining(DateTime(2026, 12, 1, 23, 59)), 0);
      expect(schedule.isActionable(DateTime(2026, 12, 1)), isTrue);
    });

    test('提前范围边界和逾期都正确进入待办', () {
      final ReminderScheduleEntry schedule = entry(
        latest: DateTime(2026, 11, 1),
      );
      expect(schedule.daysRemaining(DateTime(2026, 11, 27)), 4);
      expect(schedule.isActionable(DateTime(2026, 11, 27)), isFalse);
      expect(schedule.daysRemaining(DateTime(2026, 11, 28)), 3);
      expect(schedule.isActionable(DateTime(2026, 11, 28)), isTrue);
      expect(schedule.daysRemaining(DateTime(2026, 12, 4)), -3);
      expect(schedule.isActionable(DateTime(2026, 12, 4)), isTrue);
    });

    test('不提前的规则只在当天和逾期进入待办', () {
      final ReminderScheduleEntry schedule = entry(
        latest: DateTime(2026, 11, 1),
        advanceDays: 0,
      );
      expect(schedule.isActionable(DateTime(2026, 11, 30)), isFalse);
      expect(schedule.isActionable(DateTime(2026, 12, 1)), isTrue);
      expect(schedule.isActionable(DateTime(2026, 12, 2)), isTrue);
    });

    test('月底、跨年和闰日使用日历天数', () {
      expect(
        entry(
          latest: DateTime(2028, 2, 28),
          intervalDays: 2,
          advanceDays: 0,
        ).dueAt,
        DateTime(2028, 3, 1),
      );
      expect(
        entry(
          latest: DateTime(2026, 12, 31),
          intervalDays: 1,
          advanceDays: 0,
        ).dueAt,
        DateTime(2027, 1, 1),
      );
    });

    test('UTC 输入先转为本地日期', () {
      final DateTime latest = DateTime.utc(2026, 11, 30, 23, 30);
      final DateTime local = latest.toLocal();
      final ReminderScheduleEntry schedule = entry(
        latest: latest,
        intervalDays: 1,
        advanceDays: 0,
      );
      expect(schedule.dueAt, DateTime(local.year, local.month, local.day + 1));
    });
  });

  group('通知时刻', () {
    final ReminderScheduleEntry schedule = entry(latest: DateTime(2026, 11, 1));

    test('未来按到期日减提前天数的九点排程', () {
      expect(
        schedule.notificationAt(DateTime(2026, 11, 20, 12)),
        DateTime(2026, 11, 28, 9),
      );
    });

    test('原提醒日已过，但今天九点未到则今天九点推送', () {
      expect(
        schedule.notificationAt(DateTime(2026, 12, 2, 8, 59)),
        DateTime(2026, 12, 2, 9),
      );
    });

    test('今天九点已过则次日九点，反复计算不变成立即通知', () {
      final DateTime now = DateTime(2026, 12, 2, 12);
      expect(schedule.notificationAt(now), DateTime(2026, 12, 3, 9));
      expect(schedule.notificationAt(now), DateTime(2026, 12, 3, 9));
    });

    test('恰好指定时刻也顺延一天，保证通知始终在未来', () {
      expect(
        schedule.notificationAt(DateTime(2026, 11, 28, 9)),
        DateTime(2026, 11, 29, 9),
      );
    });

    test('支持自定义时分，跨年顺延保持本地时刻', () {
      expect(
        schedule.notificationAt(
          DateTime(2026, 12, 31, 20),
          hour: 19,
          minute: 30,
        ),
        DateTime(2027, 1, 1, 19, 30),
      );
    });

    test('提前天数等于周期时从记录当天开始提醒', () {
      expect(
        entry(
          latest: DateTime(2026, 11, 1, 8),
          advanceDays: 30,
        ).notificationAt(DateTime(2026, 11, 1, 8, 30)),
        DateTime(2026, 11, 1, 9),
      );
    });

    test('无效时分不被 DateTime 自动归一成别的日期', () {
      final DateTime now = DateTime(2026, 11, 1);
      expect(schedule.notificationAt(now, hour: -1), isNull);
      expect(schedule.notificationAt(now, hour: 24), isNull);
      expect(schedule.notificationAt(now, minute: -1), isNull);
      expect(schedule.notificationAt(now, minute: 60), isNull);
    });
  });

  test('非法周期、提前天数和数值型规则均不能调度', () {
    final DateTime latest = DateTime(2026, 11, 1);
    final DateTime now = DateTime(2026, 12, 1);
    final List<ReminderScheduleEntry> invalid = <ReminderScheduleEntry>[
      entry(latest: latest, intervalDays: 0),
      entry(latest: latest, intervalDays: -1),
      entry(latest: latest, intervalDays: 3651),
      entry(latest: latest, advanceDays: -1),
      entry(latest: latest, advanceDays: 31),
      entry(latest: latest, type: RecordType.weight),
      entry(latest: latest, type: RecordType.temperature),
    ];
    for (final ReminderScheduleEntry schedule in invalid) {
      expect(schedule.isValid, isFalse);
      expect(schedule.dueAt, isNull);
      expect(schedule.daysRemaining(now), isNull);
      expect(schedule.isActionable(now), isFalse);
      expect(schedule.notificationAt(now), isNull);
    }
  });
}

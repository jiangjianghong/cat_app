import 'package:cat_app/core/utils/date_x.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('daysBetween', () {
    test('同一天的不同时刻相差 0 天', () {
      final DateTime a = DateTime(2026, 7, 31, 8, 0);
      final DateTime b = DateTime(2026, 7, 31, 23, 30);
      expect(daysBetween(a, b), 0);
    });

    test('23:59 到次日 00:01 相差 1 个自然日', () {
      // 这是本函数存在的理由：这两个时刻只差 2 分钟，
      // DateTime.difference().inDays 会返回 0，但自然日差是 1。
      final DateTime a = DateTime(2026, 7, 31, 23, 59);
      final DateTime b = DateTime(2026, 8, 1, 0, 1);
      expect(b.difference(a).inDays, 0, reason: '证明朴素实现会算错');
      expect(daysBetween(a, b), 1);
    });

    test('跨月正确', () {
      expect(daysBetween(DateTime(2026, 7, 30), DateTime(2026, 8, 2)), 3);
    });

    test('跨年正确', () {
      expect(daysBetween(DateTime(2025, 12, 30), DateTime(2026, 1, 2)), 3);
    });

    test('闰年 2 月正确', () {
      expect(daysBetween(DateTime(2028, 2, 28), DateTime(2028, 3, 1)), 2);
    });

    test('反向为负数', () {
      expect(daysBetween(DateTime(2026, 8, 5), DateTime(2026, 8, 1)), -4);
    });
  });

  group('startOfDay', () {
    test('归一到当天零点', () {
      expect(
        startOfDay(DateTime(2026, 7, 31, 15, 42, 9)),
        DateTime(2026, 7, 31),
      );
    });
  });

  group('formatElapsed', () {
    final DateTime now = DateTime(2026, 7, 31, 10, 0);

    test('当天显示今天', () {
      expect(formatElapsed(DateTime(2026, 7, 31, 1, 0), now), '今天');
    });

    test('未来时间也按今天处理，不出现负数天', () {
      expect(formatElapsed(DateTime(2026, 8, 1), now), '今天');
    });

    test('昨天 / 前天有专属说法', () {
      expect(formatElapsed(DateTime(2026, 7, 30), now), '昨天');
      expect(formatElapsed(DateTime(2026, 7, 29), now), '前天');
    });

    test('三天及以上显示 N 天前', () {
      expect(formatElapsed(DateTime(2026, 7, 28), now), '3 天前');
      expect(formatElapsed(DateTime(2026, 7, 19), now), '12 天前');
    });
  });

  group('formatCountdown', () {
    test('逾期显示逾期 N 天', () {
      expect(formatCountdown(-5), '逾期 5 天');
      expect(formatCountdown(-1), '逾期 1 天');
    });

    test('当天到期', () {
      expect(formatCountdown(0), '今天到期');
    });

    test('明天有专属说法', () {
      expect(formatCountdown(1), '明天');
    });

    test('两天及以上显示还有 N 天', () {
      expect(formatCountdown(3), '还有 3 天');
      expect(formatCountdown(90), '还有 90 天');
    });
  });
}

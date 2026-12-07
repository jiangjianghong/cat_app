import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/models/tile_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// 首页每块磁贴显示什么，全由这个纯函数决定。
/// 它算错了，用户看到的就是错的驱虫日期——这是本项目最该被测透的逻辑。
void main() {
  final DateTime now = DateTime(2026, 7, 31, 10, 0);

  CatRecord record({
    required DateTime occurredAt,
    double? numValue,
    String type = 'weight',
  }) {
    return CatRecord(
      id: 'r_${occurredAt.millisecondsSinceEpoch}',
      catId: 'c1',
      type: type,
      occurredAt: occurredAt.millisecondsSinceEpoch,
      numValue: numValue,
      createdAt: 0,
      updatedAt: 0,
    );
  }

  ReminderRule rule({
    required int intervalDays,
    bool enabled = true,
    String recordType = 'dewormInternal',
  }) {
    return ReminderRule(
      id: 'rule1',
      catId: 'c1',
      recordType: recordType,
      intervalDays: intervalDays,
      advanceDays: 3,
      enabled: enabled,
      createdAt: 0,
      updatedAt: 0,
    );
  }

  group('空态', () {
    test('没有记录时返回 TileEmpty', () {
      expect(
        computeTileState(
          type: RecordType.weight,
          records: const <CatRecord>[],
          rule: null,
          now: now,
        ),
        isA<TileEmpty>(),
      );
    });

    test('排期型没有记录时也是 TileEmpty，不编造倒计时', () {
      final TileState state = computeTileState(
        type: RecordType.dewormInternal,
        records: const <CatRecord>[],
        rule: rule(intervalDays: 90),
        now: now,
      );
      expect(state, isA<TileEmpty>());
    });

    test('数值型记录缺 numValue 时退回空态而非显示 0', () {
      // 显示 0 kg 会让用户以为猫瘦没了。
      final TileState state = computeTileState(
        type: RecordType.weight,
        records: <CatRecord>[record(occurredAt: DateTime(2026, 7, 30))],
        rule: null,
        now: now,
      );
      expect(state, isA<TileEmpty>());
    });
  });

  group('数值型', () {
    test('单条记录：有值但 delta 为 null', () {
      final TileState state = computeTileState(
        type: RecordType.weight,
        records: <CatRecord>[
          record(occurredAt: DateTime(2026, 7, 30), numValue: 4.2),
        ],
        rule: null,
        now: now,
      );

      expect(state, isA<TileValue>());
      final TileValue v = state as TileValue;
      expect(v.value, 4.2);
      expect(v.unit, 'kg');
      expect(v.delta, isNull);
    });

    test('两条记录：delta 为最新减上一条', () {
      final TileState state = computeTileState(
        type: RecordType.weight,
        records: <CatRecord>[
          record(occurredAt: DateTime(2026, 7, 30), numValue: 4.3),
          record(occurredAt: DateTime(2026, 7, 23), numValue: 4.1),
        ],
        rule: null,
        now: now,
      );

      final TileValue v = state as TileValue;
      expect(v.value, 4.3);
      expect(v.delta, closeTo(0.2, 1e-9));
    });

    test('体重下降时 delta 为负', () {
      final TileState state = computeTileState(
        type: RecordType.weight,
        records: <CatRecord>[
          record(occurredAt: DateTime(2026, 7, 30), numValue: 4.0),
          record(occurredAt: DateTime(2026, 7, 23), numValue: 4.5),
        ],
        rule: null,
        now: now,
      );
      expect((state as TileValue).delta, closeTo(-0.5, 1e-9));
    });

    test('数值型即使有 enabled 的规则也不显示倒计时', () {
      // display == value 的类型不参与 countdown/elapsed 切换。
      final TileState state = computeTileState(
        type: RecordType.weight,
        records: <CatRecord>[
          record(occurredAt: DateTime(2026, 7, 30), numValue: 4.2),
        ],
        rule: rule(intervalDays: 30),
        now: now,
      );
      expect(state, isA<TileValue>());
    });

    test('体温用自己的单位', () {
      final TileState state = computeTileState(
        type: RecordType.temperature,
        records: <CatRecord>[
          record(
            occurredAt: DateTime(2026, 7, 30),
            numValue: 38.5,
            type: 'temperature',
          ),
        ],
        rule: null,
        now: now,
      );
      expect((state as TileValue).unit, '℃');
    });
  });

  group('排期型 · 未启用提醒', () {
    test('规则为 null 时显示已过天数', () {
      final TileState state = computeTileState(
        type: RecordType.bath,
        records: <CatRecord>[
          record(occurredAt: DateTime(2026, 7, 19), type: 'bath'),
        ],
        rule: null,
        now: now,
      );

      expect(state, isA<TileElapsed>());
      expect((state as TileElapsed).daysSince, 12);
    });

    test('规则存在但 enabled 为 false 时同样显示已过天数', () {
      final TileState state = computeTileState(
        type: RecordType.bath,
        records: <CatRecord>[
          record(occurredAt: DateTime(2026, 7, 19), type: 'bath'),
        ],
        rule: rule(intervalDays: 30, enabled: false, recordType: 'bath'),
        now: now,
      );
      expect(state, isA<TileElapsed>());
    });

    test('开启提醒后同一份数据变成倒计时——运行时切换而非类型写死', () {
      final List<CatRecord> records = <CatRecord>[
        record(occurredAt: DateTime(2026, 7, 19), type: 'bath'),
      ];

      final TileState off = computeTileState(
        type: RecordType.bath,
        records: records,
        rule: rule(intervalDays: 30, enabled: false, recordType: 'bath'),
        now: now,
      );
      final TileState on = computeTileState(
        type: RecordType.bath,
        records: records,
        rule: rule(intervalDays: 30, recordType: 'bath'),
        now: now,
      );

      expect(off, isA<TileElapsed>());
      expect(on, isA<TileCountdown>());
    });
  });

  group('排期型 · 倒计时边界', () {
    TileCountdown countdownFor(DateTime lastRecord, int intervalDays) {
      return computeTileState(
            type: RecordType.dewormInternal,
            records: <CatRecord>[
              record(occurredAt: lastRecord, type: 'dewormInternal'),
            ],
            rule: rule(intervalDays: intervalDays),
            now: now,
          )
          as TileCountdown;
    }

    test('刚记录完：剩余天数等于周期，进度为 0', () {
      final TileCountdown c = countdownFor(DateTime(2026, 7, 31, 9), 30);
      expect(c.daysRemaining, 30);
      expect(c.progress, 0.0);
      expect(c.isOverdue, isFalse);
    });

    test('周期过半：进度约 0.5', () {
      final TileCountdown c = countdownFor(DateTime(2026, 7, 16), 30);
      expect(c.daysRemaining, 15);
      expect(c.progress, closeTo(0.5, 1e-9));
    });

    test('正好到期日：剩余 0 天，尚未逾期', () {
      final TileCountdown c = countdownFor(DateTime(2026, 7, 1), 30);
      expect(c.daysRemaining, 0);
      expect(c.isOverdue, isFalse);
      expect(c.progress, 1.0);
    });

    test('逾期：剩余为负，进度钳制在 1.0', () {
      final TileCountdown c = countdownFor(DateTime(2026, 6, 26), 30);
      expect(c.daysRemaining, -5);
      expect(c.isOverdue, isTrue);
      expect(c.progress, 1.0, reason: '进度环不能画超过一圈');
    });

    test('严重逾期进度依然是 1.0 不溢出', () {
      final TileCountdown c = countdownFor(DateTime(2025, 1, 1), 30);
      expect(c.progress, 1.0);
      expect(c.daysRemaining, lessThan(0));
    });

    test('dueAt 为最近记录当天零点加周期天数', () {
      final TileCountdown c = countdownFor(DateTime(2026, 7, 1, 15, 30), 30);
      expect(c.dueAt, DateTime(2026, 7, 31));
    });

    test('跨夏令时日期仍保持到期日本地零点', () {
      for (final DateTime latest in <DateTime>[
        DateTime(2026, 3, 1, 15),
        DateTime(2026, 10, 25, 15),
      ]) {
        final TileCountdown c = countdownFor(latest, 30);
        expect(c.dueAt, DateTime(latest.year, latest.month, latest.day + 30));
        expect(c.dueAt.hour, 0);
      }
    });

    test('长周期（疫苗 365 天）计算正确', () {
      final TileCountdown c = countdownFor(DateTime(2026, 3, 1), 365);
      expect(c.daysRemaining, 213);
      expect(c.progress, closeTo(152 / 365, 1e-9));
    });
  });
}

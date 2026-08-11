import 'package:cat_app/data/models/record_type.dart';
import 'package:flutter_test/flutter_test.dart';

/// 这些测试守护的是整个工程的复杂度收敛点。
///
/// 16 种记录类型的元数据一旦出现缺漏或自相矛盾，磁贴、抽屉、记录弹窗、
/// 提醒调度会同时出错，而且症状分散在四个 feature 里很难定位。
/// 在这里一次性锁死不变式，比在每个 UI 里各写一遍防御代码划算得多。
void main() {
  group('类型总数与分类', () {
    test('共 16 种记录类型', () {
      expect(RecordType.values.length, 16);
    });

    test('四个分类的成员数为 2 / 5 / 5 / 4', () {
      int countOf(RecordCategory c) =>
          RecordType.values.where((RecordType t) => t.category == c).length;

      expect(countOf(RecordCategory.body), 2);
      expect(countOf(RecordCategory.medical), 5);
      expect(countOf(RecordCategory.grooming), 5);
      expect(countOf(RecordCategory.daily), 4);
    });

    test('grouped 覆盖全部类型且不重不漏', () {
      final Map<RecordCategory, List<RecordType>> grouped = RecordType.grouped;
      expect(grouped.keys.length, RecordCategory.values.length);

      final List<RecordType> flat =
          grouped.values.expand((List<RecordType> e) => e).toList();
      expect(flat.length, RecordType.values.length);
      expect(flat.toSet().length, RecordType.values.length);
    });

    test('显示名非空且互不重复', () {
      final Set<String> labels =
          RecordType.values.map((RecordType t) => t.label).toSet();
      expect(labels.length, RecordType.values.length);
      expect(labels.any((String l) => l.trim().isEmpty), isFalse);
    });
  });

  group('表单归并', () {
    test('16 种类型归并为 6 种表单，各自数量正确', () {
      int countOf(RecordFormKind f) =>
          RecordType.values.where((RecordType t) => t.form == f).length;

      expect(countOf(RecordFormKind.numeric), 2);
      expect(countOf(RecordFormKind.chips), 5);
      expect(countOf(RecordFormKind.segmented), 1);
      expect(countOf(RecordFormKind.timeOnly), 6);
      expect(countOf(RecordFormKind.narrative), 1);
      expect(countOf(RecordFormKind.composite), 1);
    });

    test('每种表单形态都至少被一种类型使用', () {
      for (final RecordFormKind f in RecordFormKind.values) {
        expect(
          RecordType.values.any((RecordType t) => t.form == f),
          isTrue,
          reason: '$f 没有任何类型使用，应删除该形态或补上类型',
        );
      }
    });
  });

  group('数值规格', () {
    test('numeric 表单必须有 NumericSpec，其他表单必须没有', () {
      for (final RecordType t in RecordType.values) {
        if (t.form == RecordFormKind.numeric) {
          expect(t.numeric, isNotNull, reason: '${t.label} 缺少 NumericSpec');
        } else {
          expect(t.numeric, isNull, reason: '${t.label} 不该有 NumericSpec');
        }
      }
    });

    test('数值范围合法且步长为正', () {
      for (final RecordType t in RecordType.values) {
        final NumericSpec? spec = t.numeric;
        if (spec == null) continue;
        expect(spec.max, greaterThan(spec.min), reason: '${t.label} 范围颠倒');
        expect(spec.step, greaterThan(0));
        expect(spec.unit.trim(), isNotEmpty);
      }
    });

    test('体重与体温的范围符合 spec', () {
      expect(RecordType.weight.numeric!.min, 0.5);
      expect(RecordType.weight.numeric!.max, 15.0);
      expect(RecordType.weight.numeric!.unit, 'kg');
      expect(RecordType.temperature.numeric!.min, 35.0);
      expect(RecordType.temperature.numeric!.max, 42.0);
    });
  });

  group('磁贴展示样式', () {
    test('display 为 value 的必定是 numeric 表单', () {
      for (final RecordType t in RecordType.values) {
        if (t.display == TileDisplayKind.value) {
          expect(t.form, RecordFormKind.numeric, reason: '${t.label} 无数值却要显示数值');
        }
      }
    });

    test('只有体重和体温是 value 型', () {
      final List<RecordType> valueTypes = RecordType.values
          .where((RecordType t) => t.display == TileDisplayKind.value)
          .toList();
      expect(valueTypes, <RecordType>[RecordType.weight, RecordType.temperature]);
    });
  });

  group('默认提醒周期', () {
    test('默认启用提醒的类型必须有周期天数', () {
      for (final RecordType t in RecordType.values) {
        if (t.defaultReminderEnabled) {
          expect(
            t.defaultIntervalDays,
            isNotNull,
            reason: '${t.label} 默认开提醒却没有周期',
          );
        }
      }
    });

    test('周期天数为正', () {
      for (final RecordType t in RecordType.values) {
        final int? days = t.defaultIntervalDays;
        if (days != null) expect(days, greaterThan(0));
      }
    });

    test('周期值与 spec 3.3 一致', () {
      expect(RecordType.dewormInternal.defaultIntervalDays, 90);
      expect(RecordType.dewormExternal.defaultIntervalDays, 30);
      expect(RecordType.vaccine.defaultIntervalDays, 365);
      expect(RecordType.checkup.defaultIntervalDays, 180);
      expect(RecordType.nailTrim.defaultIntervalDays, 14);
      expect(RecordType.bath.defaultIntervalDays, 30);
      expect(RecordType.litterChange.defaultIntervalDays, 7);
    });

    test('洗澡与换猫砂有周期但默认不启用提醒', () {
      expect(RecordType.bath.defaultReminderEnabled, isFalse);
      expect(RecordType.litterChange.defaultReminderEnabled, isFalse);
      expect(RecordType.dewormInternal.defaultReminderEnabled, isTrue);
      expect(RecordType.vaccine.defaultReminderEnabled, isTrue);
    });

    test('hasSchedule 与 defaultIntervalDays 一致', () {
      for (final RecordType t in RecordType.values) {
        expect(t.hasSchedule, t.defaultIntervalDays != null);
      }
    });
  });

  group('序列化', () {
    test('storageKey 用枚举名，稳定且互不重复', () {
      final Set<String> keys =
          RecordType.values.map((RecordType t) => t.storageKey).toSet();
      expect(keys.length, RecordType.values.length);
    });

    test('fromStorageKey 能往返', () {
      for (final RecordType t in RecordType.values) {
        expect(RecordType.fromStorageKey(t.storageKey), t);
      }
    });

    test('未知 key 返回 null 而不是抛异常', () {
      // 数据库里可能残留旧版本或将来同步下来的未知类型，
      // 一个坏值不该让整个首页崩掉。
      expect(RecordType.fromStorageKey('nonexistent_type'), isNull);
    });
  });
}

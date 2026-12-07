import 'package:cat_app/data/models/history_range.dart';
import 'package:cat_app/data/models/record_presentation.dart';
import 'package:cat_app/data/models/record_statistics.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:flutter_test/flutter_test.dart';

RecordPresentation presentation({
  required String id,
  required DateTime at,
  RecordType type = RecordType.bath,
  double? value,
  DateTime? createdAt,
  Map<String, String> details = const <String, String>{},
}) => RecordPresentation(
  recordId: id,
  catId: 'cat',
  type: type,
  occurredAt: at,
  createdAt: createdAt,
  primarySummary: '摘要',
  numericValue: value,
  details: details,
  photoPaths: const <String>[],
);

void main() {
  final DateTime now = DateTime(2026, 9, 8, 23, 30);

  test('30/90 天包含今天，以本地自然日构造半开边界', () {
    final HistoryBounds days30 = boundsForRange(HistoryRange.days30, now);
    final HistoryBounds days90 = boundsForRange(HistoryRange.days90, now);
    expect(days30.startInclusive, DateTime(2026, 8, 10));
    expect(days30.endExclusive, DateTime(2026, 9, 9));
    expect(days90.startInclusive, DateTime(2026, 6, 11));
    expect(days90.endExclusive, DateTime(2026, 9, 9));
    final HistoryBounds all = boundsForRange(HistoryRange.all, now);
    expect(all.startInclusive, isNull);
    expect(all.endExclusive, isNull);
  });

  test('范围先将 UTC 时钟转换为设备本地日期', () {
    final DateTime utc = DateTime.utc(2026, 9, 8, 23, 30);
    final DateTime local = utc.toLocal();
    final HistoryBounds bounds = boundsForRange(HistoryRange.days30, utc);
    expect(
      bounds.startInclusive,
      DateTime(local.year, local.month, local.day - 29),
    );
    expect(
      bounds.endExclusive,
      DateTime(local.year, local.month, local.day + 1),
    );
    expect(bounds.startInclusive!.isUtc, isFalse);
  });

  test('16 种类型都有确定统计策略', () {
    for (final RecordType type in RecordType.values) {
      final RecordStatistics result = buildRecordStatistics(
        type: type,
        records: const <RecordPresentation>[],
        now: now,
      );
      switch (type) {
        case RecordType.weight:
        case RecordType.temperature:
          expect(result, isA<NumericStatistics>(), reason: type.name);
        case RecordType.vaccine:
        case RecordType.anomaly:
        case RecordType.diary:
          expect(result, isA<CategoricalStatistics>(), reason: type.name);
        default:
          expect(result, isA<FrequencyStatistics>(), reason: type.name);
      }
    }
  });

  test('连续数值保留原始精度和同日多点并按时间升序', () {
    final NumericStatistics result =
        buildRecordStatistics(
              type: RecordType.weight,
              records: <RecordPresentation>[
                presentation(
                  id: 'late',
                  at: DateTime(2026, 9, 8, 20),
                  type: RecordType.weight,
                  value: 4.2345,
                ),
                presentation(
                  id: 'early',
                  at: DateTime(2026, 9, 8, 8),
                  type: RecordType.weight,
                  value: 4.1234,
                ),
              ],
              now: now,
            )
            as NumericStatistics;
    expect(result.points.map((NumericPoint point) => point.recordId), <String>[
      'early',
      'late',
    ]);
    expect(result.points.first.value, 4.1234);
    expect(result.latest, 4.2345);
    expect(result.previousDelta, closeTo(0.1111, 0.0000001));
    expect(result.minimum, 4.1234);
    expect(result.maximum, 4.2345);
    expect(() => result.points.clear(), throwsUnsupportedError);
  });

  test('数值排序使用录入时间和 id 稳定处理同毫秒记录', () {
    final DateTime at = DateTime(2026, 9, 8);
    final NumericStatistics result =
        buildRecordStatistics(
              type: RecordType.weight,
              records: <RecordPresentation>[
                presentation(
                  id: 'c',
                  at: at,
                  createdAt: at.add(const Duration(hours: 1)),
                  type: RecordType.weight,
                  value: 3,
                ),
                presentation(
                  id: 'b',
                  at: at,
                  createdAt: at,
                  type: RecordType.weight,
                  value: 2,
                ),
                presentation(
                  id: 'a',
                  at: at,
                  createdAt: at,
                  type: RecordType.weight,
                  value: 1,
                ),
              ],
              now: now,
            )
            as NumericStatistics;
    expect(result.points.map((NumericPoint point) => point.recordId), <String>[
      'b',
      'a',
      'c',
    ]);
    expect(result.latest, 3);
    expect(result.previousDelta, 2);
  });

  test('同发生与录入时间时最新值和历史的 id 升序一致', () {
    final result =
        buildRecordStatistics(
              type: RecordType.weight,
              records: [
                presentation(
                  id: 'a',
                  at: now,
                  createdAt: now,
                  type: RecordType.weight,
                  value: 4,
                ),
                presentation(
                  id: 'z',
                  at: now,
                  createdAt: now,
                  type: RecordType.weight,
                  value: 5,
                ),
              ],
              now: now,
            )
            as NumericStatistics;
    expect(result.latest, 4);
    expect(result.previousDelta, -1);
    expect(result.points.map((point) => point.recordId), ['z', 'a']);
  });

  test('数值统计忽略缺失非有限值及其他类型，不解析展示摘要', () {
    final NumericStatistics result =
        buildRecordStatistics(
              type: RecordType.weight,
              records: <RecordPresentation>[
                presentation(id: 'missing', at: now, type: RecordType.weight),
                presentation(
                  id: 'nan',
                  at: now,
                  type: RecordType.weight,
                  value: double.nan,
                ),
                presentation(
                  id: 'infinity',
                  at: now,
                  type: RecordType.weight,
                  value: double.infinity,
                ),
                presentation(
                  id: 'other',
                  at: now,
                  type: RecordType.temperature,
                  value: 38.5,
                ),
                presentation(
                  id: 'valid',
                  at: now,
                  type: RecordType.weight,
                  value: 4.12,
                ),
              ],
              now: now,
            )
            as NumericStatistics;
    expect(result.points.single.recordId, 'valid');
    expect(result.latest, 4.12);
    expect(result.previousDelta, isNull);
    final NumericStatistics empty =
        buildRecordStatistics(
              type: RecordType.weight,
              records: const <RecordPresentation>[],
              now: now,
            )
            as NumericStatistics;
    expect(empty.points, isEmpty);
    expect(empty.latest, isNull);
    expect(empty.minimum, isNull);
    expect(empty.maximum, isNull);
  });

  test('月桶补足最近 12 个自然月并排除区间外月份', () {
    final FrequencyStatistics result =
        buildRecordStatistics(
              type: RecordType.bath,
              records: <RecordPresentation>[
                presentation(id: 'old', at: DateTime(2025, 9, 30, 23, 59)),
                presentation(id: 'first', at: DateTime(2025, 10, 1)),
                presentation(id: 'current', at: DateTime(2026, 9, 8)),
                presentation(id: 'future', at: DateTime(2026, 10, 1)),
                presentation(
                  id: 'other',
                  at: DateTime(2026, 9, 8),
                  type: RecordType.foodChange,
                ),
              ],
              now: now,
            )
            as FrequencyStatistics;
    expect(result.months, hasLength(12));
    expect(result.months.first.month, DateTime(2025, 10));
    expect(result.months.last.month, DateTime(2026, 9));
    expect(result.months.first.count, 1);
    expect(result.months.last.count, 1);
    expect(
      result.months
          .skip(1)
          .take(10)
          .every((MonthCount month) => month.count == 0),
      isTrue,
    );
    expect(() => result.months.clear(), throwsUnsupportedError);
  });

  test('平均间隔使用相邻自然日，同日保留为零天', () {
    final FrequencyStatistics result =
        buildRecordStatistics(
              type: RecordType.bath,
              records: <RecordPresentation>[
                presentation(id: 'c', at: DateTime(2026, 8, 1, 12)),
                presentation(id: 'a', at: DateTime(2026, 7, 31, 23, 59)),
                presentation(id: 'b', at: DateTime(2026, 8, 1, 0, 1)),
              ],
              now: now,
            )
            as FrequencyStatistics;
    expect(result.averageIntervalDays, 0.5);
    expect(result.latestAt, DateTime(2026, 8, 1, 12));
    final FrequencyStatistics one =
        buildRecordStatistics(
              type: RecordType.bath,
              records: <RecordPresentation>[presentation(id: 'one', at: now)],
              now: now,
            )
            as FrequencyStatistics;
    expect(one.averageIntervalDays, isNull);
  });

  test('分类使用每类回退值，按数量降序和标签升序', () {
    for (final (RecordType type, String key, String fallback)
        in <(RecordType, String, String)>[
          (RecordType.vaccine, '疫苗种类', '其他'),
          (RecordType.anomaly, '异常类型', '未分类'),
          (RecordType.diary, '心情', '未标记'),
        ]) {
      final CategoricalStatistics result =
          buildRecordStatistics(
                type: type,
                records: <RecordPresentation>[
                  presentation(
                    id: 'a',
                    at: now,
                    type: type,
                    details: <String, String>{key: 'B'},
                  ),
                  presentation(
                    id: 'b',
                    at: now,
                    type: type,
                    details: <String, String>{key: 'A'},
                  ),
                  presentation(
                    id: 'c',
                    at: now,
                    type: type,
                    details: <String, String>{key: 'B'},
                  ),
                  presentation(id: 'd', at: now, type: type),
                  presentation(
                    id: 'e',
                    at: now,
                    type: type,
                    details: <String, String>{key: '  '},
                  ),
                  presentation(id: 'f', at: now, type: RecordType.bath),
                ],
                now: now,
              )
              as CategoricalStatistics;
      final List<CategoryCount> expected =
          <CategoryCount>[
            const CategoryCount(label: 'B', count: 2),
            CategoryCount(label: fallback, count: 2),
            const CategoryCount(label: 'A', count: 1),
          ]..sort((CategoryCount a, CategoryCount b) {
            final int counts = b.count.compareTo(a.count);
            return counts != 0 ? counts : a.label.compareTo(b.label);
          });
      expect(
        result.distribution.map(
          (CategoryCount item) => '${item.label}:${item.count}',
        ),
        expected.map((CategoryCount item) => '${item.label}:${item.count}'),
      );
      expect(result.activity.months.last.count, 5);
      expect(() => result.distribution.clear(), throwsUnsupportedError);
    }
  });

  test('降采样保留首尾与每个桶极值并维持原始顺序', () {
    final List<NumericPoint> raw = List<NumericPoint>.generate(
      100,
      (int index) => NumericPoint(
        recordId: '$index',
        occurredAt: now.add(Duration(minutes: index)),
        value: index == 51
            ? 99
            : index == 52
            ? -99
            : index.toDouble(),
      ),
    );
    final List<NumericPoint> result = downsampleTrend(raw, pixelWidth: 10);
    expect(result.first, same(raw.first));
    expect(result.last, same(raw.last));
    expect(result, contains(raw[51]));
    expect(result, contains(raw[52]));
    expect(result.length, lessThanOrEqualTo(22));
    final List<int> indices = result
        .map((NumericPoint point) => int.parse(point.recordId))
        .toList();
    expect(indices, orderedEquals(indices.toList()..sort()));
    expect(() => result.clear(), throwsUnsupportedError);
  });

  test('降采样稀疏数据不变化，零宽也保留端点且按 id 去重', () {
    final NumericPoint a = NumericPoint(
      recordId: 'a',
      occurredAt: now,
      value: 1,
    );
    final NumericPoint b = NumericPoint(
      recordId: 'b',
      occurredAt: now,
      value: 2,
    );
    final List<NumericPoint> sparse = downsampleTrend(<NumericPoint>[
      a,
      b,
    ], pixelWidth: 10);
    expect(sparse, <NumericPoint>[a, b]);
    expect(() => sparse.add(a), throwsUnsupportedError);
    expect(downsampleTrend(const <NumericPoint>[], pixelWidth: 0), isEmpty);
    final List<NumericPoint> raw = <NumericPoint>[a, a, b, b];
    expect(downsampleTrend(raw, pixelWidth: 0), <NumericPoint>[a, b]);
  });
}

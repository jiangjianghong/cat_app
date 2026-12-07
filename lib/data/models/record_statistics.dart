import 'package:flutter/foundation.dart';

import 'record_presentation.dart';
import 'record_type.dart';

@immutable
class NumericPoint {
  const NumericPoint({
    required this.recordId,
    required this.occurredAt,
    required this.value,
  });

  final String recordId;
  final DateTime occurredAt;
  final double value;
}

@immutable
class MonthCount {
  const MonthCount({required this.month, required this.count});

  /// Local midnight on the first day of this month.
  final DateTime month;
  final int count;
}

@immutable
class CategoryCount {
  const CategoryCount({required this.label, required this.count});

  final String label;
  final int count;
}

@immutable
sealed class RecordStatistics {
  const RecordStatistics();
}

final class NumericStatistics extends RecordStatistics {
  const NumericStatistics({
    required this.points,
    required this.latest,
    required this.previousDelta,
    required this.minimum,
    required this.maximum,
  });

  final List<NumericPoint> points;
  final double? latest;
  final double? previousDelta;
  final double? minimum;
  final double? maximum;
}

final class FrequencyStatistics extends RecordStatistics {
  const FrequencyStatistics({
    required this.months,
    required this.latestAt,
    required this.averageIntervalDays,
  });

  final List<MonthCount> months;
  final DateTime? latestAt;
  final double? averageIntervalDays;
}

final class CategoricalStatistics extends RecordStatistics {
  const CategoricalStatistics({
    required this.activity,
    required this.distribution,
  });

  final FrequencyStatistics activity;
  final List<CategoryCount> distribution;
}

RecordStatistics buildRecordStatistics({
  required RecordType type,
  required List<RecordPresentation> records,
  required DateTime now,
}) {
  final List<RecordPresentation> matching =
      records.where((RecordPresentation record) => record.type == type).toList()
        ..sort(_compareRecords);
  return switch (type) {
    RecordType.weight || RecordType.temperature => _numeric(matching),
    RecordType.vaccine => _categorical(
      matching,
      now,
      categoryKey: '疫苗种类',
      fallback: '其他',
    ),
    RecordType.anomaly => _categorical(
      matching,
      now,
      categoryKey: '异常类型',
      fallback: '未分类',
    ),
    RecordType.diary => _categorical(
      matching,
      now,
      categoryKey: '心情',
      fallback: '未标记',
    ),
    RecordType.dewormInternal ||
    RecordType.dewormExternal ||
    RecordType.checkup ||
    RecordType.medication ||
    RecordType.bath ||
    RecordType.nailTrim ||
    RecordType.brushing ||
    RecordType.toothBrushing ||
    RecordType.earCleaning ||
    RecordType.foodChange ||
    RecordType.litterChange => _frequency(matching, now),
  };
}

int _compareRecords(RecordPresentation a, RecordPresentation b) {
  final int occurred = a.occurredAt.compareTo(b.occurredAt);
  if (occurred != 0) return occurred;
  final int created = (a.createdAt ?? a.occurredAt).compareTo(
    b.createdAt ?? b.occurredAt,
  );
  // Reverse the history order completely, including its ascending id tie-break.
  return created != 0 ? created : b.recordId.compareTo(a.recordId);
}

NumericStatistics _numeric(List<RecordPresentation> records) {
  final List<NumericPoint> points = <NumericPoint>[];
  double? minimum;
  double? maximum;
  for (final RecordPresentation record in records) {
    final double? value = record.numericValue;
    if (value == null || !value.isFinite) continue;
    points.add(
      NumericPoint(
        recordId: record.recordId,
        occurredAt: record.occurredAt.toLocal(),
        value: value,
      ),
    );
    if (minimum == null || value < minimum) minimum = value;
    if (maximum == null || value > maximum) maximum = value;
  }
  return NumericStatistics(
    points: List<NumericPoint>.unmodifiable(points),
    latest: points.lastOrNull?.value,
    previousDelta: points.length < 2
        ? null
        : points.last.value - points[points.length - 2].value,
    minimum: minimum,
    maximum: maximum,
  );
}

List<RecordPresentation> _withinRecentTwelveMonths(
  List<RecordPresentation> records,
  DateTime localNow,
) {
  final DateTime firstMonth = DateTime(localNow.year, localNow.month - 11);
  final DateTime endExclusive = DateTime(
    localNow.year,
    localNow.month + 1,
  );
  return records.where((RecordPresentation record) {
    final DateTime at = record.occurredAt.toLocal();
    return !at.isBefore(firstMonth) && at.isBefore(endExclusive);
  }).toList();
}

FrequencyStatistics _frequency(List<RecordPresentation> records, DateTime now) {
  final DateTime localNow = now.toLocal();
  final DateTime firstMonth = DateTime(localNow.year, localNow.month - 11);
  final List<RecordPresentation> scoped = _withinRecentTwelveMonths(
    records,
    localNow,
  );
  final List<int> counts = List<int>.filled(12, 0);
  for (final RecordPresentation record in scoped) {
    final DateTime at = record.occurredAt.toLocal();
    final int index =
        (at.year - firstMonth.year) * 12 + at.month - firstMonth.month;
    if (index >= 0 && index < counts.length) counts[index]++;
  }
  double? averageIntervalDays;
  if (scoped.length > 1) {
    int totalDays = 0;
    for (int i = 1; i < scoped.length; i++) {
      totalDays += _calendarDay(
        scoped[i].occurredAt,
      ).difference(_calendarDay(scoped[i - 1].occurredAt)).inDays;
    }
    averageIntervalDays = totalDays / (scoped.length - 1);
  }
  return FrequencyStatistics(
    months: List<MonthCount>.unmodifiable(
      List<MonthCount>.generate(
        12,
        (int index) => MonthCount(
          month: DateTime(firstMonth.year, firstMonth.month + index),
          count: counts[index],
        ),
      ),
    ),
    latestAt: scoped.lastOrNull?.occurredAt.toLocal(),
    averageIntervalDays: averageIntervalDays,
  );
}

/// Calendar arithmetic in UTC avoids 23/25 hour local days at DST changes.
DateTime _calendarDay(DateTime date) {
  final DateTime local = date.toLocal();
  return DateTime.utc(local.year, local.month, local.day);
}

CategoricalStatistics _categorical(
  List<RecordPresentation> records,
  DateTime now, {
  required String categoryKey,
  required String fallback,
}) {
  final DateTime localNow = now.toLocal();
  final List<RecordPresentation> scoped = _withinRecentTwelveMonths(
    records,
    localNow,
  );
  final Map<String, int> counts = <String, int>{};
  for (final RecordPresentation record in scoped) {
    final String? value = record.details[categoryKey]?.trim();
    final String label = value == null || value.isEmpty ? fallback : value;
    counts.update(label, (int count) => count + 1, ifAbsent: () => 1);
  }
  final List<CategoryCount> distribution =
      counts.entries
          .map(
            (MapEntry<String, int> entry) =>
                CategoryCount(label: entry.key, count: entry.value),
          )
          .toList()
        ..sort((CategoryCount a, CategoryCount b) {
          final int count = b.count.compareTo(a.count);
          return count != 0 ? count : a.label.compareTo(b.label);
        });
  return CategoricalStatistics(
    activity: _frequency(scoped, localNow),
    distribution: List<CategoryCount>.unmodifiable(distribution),
  );
}

/// Keeps bucket extrema for painting; selection and summaries use raw points.
List<NumericPoint> downsampleTrend(
  List<NumericPoint> raw, {
  required int pixelWidth,
}) {
  final int bucketCount = pixelWidth > 0 ? pixelWidth : 1;
  if (raw.length <= bucketCount * 2) {
    return List<NumericPoint>.unmodifiable(raw);
  }
  final Set<int> indices = <int>{0, raw.length - 1};
  for (int bucket = 0; bucket < bucketCount; bucket++) {
    final int start = bucket * raw.length ~/ bucketCount;
    final int end = (bucket + 1) * raw.length ~/ bucketCount;
    int minimum = start;
    int maximum = start;
    for (int index = start + 1; index < end; index++) {
      if (raw[index].value < raw[minimum].value) minimum = index;
      if (raw[index].value > raw[maximum].value) maximum = index;
    }
    indices.addAll(<int>[minimum, maximum]);
  }
  final List<int> sorted = indices.toList()..sort();
  final Set<String> seen = <String>{};
  return List<NumericPoint>.unmodifiable(
    sorted
        .map((int index) => raw[index])
        .where((NumericPoint point) => seen.add(point.recordId)),
  );
}

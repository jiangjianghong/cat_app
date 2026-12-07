import 'package:flutter/foundation.dart';

enum HistoryRange { days30, days90, all }

@immutable
class HistoryBounds {
  const HistoryBounds({this.startInclusive, this.endExclusive});

  final DateTime? startInclusive;
  final DateTime? endExclusive;
}

/// Includes today and the preceding 29/89 local calendar days.
HistoryBounds boundsForRange(HistoryRange range, DateTime now) {
  if (range == HistoryRange.all) return const HistoryBounds();
  final DateTime local = now.toLocal();
  final int precedingDays = range == HistoryRange.days30 ? 29 : 89;
  return HistoryBounds(
    startInclusive: DateTime(
      local.year,
      local.month,
      local.day - precedingDays,
    ),
    endExclusive: DateTime(local.year, local.month, local.day + 1),
  );
}

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/database.dart';
import '../../data/models/history_range.dart';
import '../../data/models/record_presentation.dart';
import '../../data/models/record_statistics.dart';
import '../../data/models/record_type.dart';
import '../../data/providers.dart';

typedef WeightHistoryKey = ({String catId, HistoryRange range});

/// Refresh calendar-based ranges whenever [localDayProvider] advances or resumes.
final historyNowProvider = Provider<DateTime>((Ref ref) {
  ref.watch(localDayProvider);
  return DateTime.now();
});

class HistoryLimitController extends Notifier<int> {
  HistoryLimitController(this.key);
  final Object key;

  @override
  int build() => 40;

  void loadMore({bool explicit = false}) {
    if (state >= 1000 && !explicit) return;
    state += 40;
  }
}

final catTimelineLimitProvider = NotifierProvider.autoDispose
    .family<HistoryLimitController, int, String>(HistoryLimitController.new);

class HistoryWindow {
  const HistoryWindow({
    required this.records,
    required this.hasMore,
    required this.autoLoadEnabled,
  });
  final List<RecordPresentation> records;
  final bool hasMore;
  final bool autoLoadEnabled;

  factory HistoryWindow.fromRows(List<CatRecord> rows, int limit) {
    final seen = <String>{};
    final records = rows
        .map(RecordPresentation.fromRecord)
        .whereType<RecordPresentation>()
        .where((record) => seen.add(record.recordId))
        .toList();
    return HistoryWindow(
      records: List.unmodifiable(records.take(limit)),
      hasMore: records.length > limit,
      autoLoadEnabled: limit < 1000,
    );
  }
}

final catTimelineProvider = StreamProvider.autoDispose
    .family<HistoryWindow, String>((Ref ref, String id) {
      final limit = ref.watch(catTimelineLimitProvider(id));
      return ref
          .watch(recordRepositoryProvider)
          .watchTimeline(id, limit: limit + 1)
          .map((rows) => HistoryWindow.fromRows(rows, limit));
    });

final weightHistoryProvider = StreamProvider.autoDispose
    .family<NumericStatistics, WeightHistoryKey>((
      Ref ref,
      WeightHistoryKey key,
    ) {
      final now = ref.watch(historyNowProvider);
      final bounds = boundsForRange(key.range, now);
      return ref
          .watch(recordRepositoryProvider)
          .watchRange(
            key.catId,
            RecordType.weight,
            startInclusive: bounds.startInclusive,
            endExclusive: bounds.endExclusive,
          )
          .map(
            (rows) =>
                buildRecordStatistics(
                      type: RecordType.weight,
                      records: rows
                          .map(RecordPresentation.fromRecord)
                          .whereType<RecordPresentation>()
                          .toList(),
                      now: now,
                    )
                    as NumericStatistics,
          );
    });

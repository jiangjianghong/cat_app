import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/history_range.dart';
import '../../data/models/record_presentation.dart';
import '../../data/models/record_statistics.dart';
import '../../data/models/record_type.dart';
import '../../data/providers.dart';
import '../cat/cat_profile_providers.dart';
import '../settings/app_settings.dart';

typedef RecordTypeDetailKey = ({String catId, RecordType type});

final recordTypeHistoryLimitProvider = NotifierProvider.autoDispose
    .family<HistoryLimitController, int, RecordTypeDetailKey>(
      HistoryLimitController.new,
    );

class RecordTypeRangeController extends Notifier<HistoryRange> {
  RecordTypeRangeController(this.key);
  final RecordTypeDetailKey key;
  @override
  HistoryRange build() =>
      ref.read(appSettingsProvider).value?.defaultHistoryRange ??
      HistoryRange.days90;
  void select(HistoryRange range) => state = range;
}

final recordTypeRangeProvider = NotifierProvider.autoDispose
    .family<RecordTypeRangeController, HistoryRange, RecordTypeDetailKey>(
      RecordTypeRangeController.new,
    );

final recordTypeHistoryProvider = StreamProvider.autoDispose
    .family<HistoryWindow, RecordTypeDetailKey>((
      Ref ref,
      RecordTypeDetailKey key,
    ) {
      final limit = ref.watch(recordTypeHistoryLimitProvider(key));
      return ref
          .watch(recordRepositoryProvider)
          .watchTypeHistory(key.catId, key.type, limit: limit + 1)
          .map((rows) => HistoryWindow.fromRows(rows, limit));
    });

final recordTypeStatisticsProvider = StreamProvider.autoDispose
    .family<RecordStatistics, RecordTypeDetailKey>((
      Ref ref,
      RecordTypeDetailKey key,
    ) {
      final now = ref.watch(historyNowProvider);
      final local = now.toLocal();
      final bounds = key.type.numeric != null
          ? boundsForRange(ref.watch(recordTypeRangeProvider(key)), local)
          : HistoryBounds(
              startInclusive: DateTime(local.year, local.month - 11),
              endExclusive: DateTime(local.year, local.month, local.day + 1),
            );
      return ref
          .watch(recordRepositoryProvider)
          .watchRange(
            key.catId,
            key.type,
            startInclusive: bounds.startInclusive,
            endExclusive: bounds.endExclusive,
          )
          .map(
            (rows) => buildRecordStatistics(
              type: key.type,
              records: rows
                  .map(RecordPresentation.fromRecord)
                  .whereType<RecordPresentation>()
                  .toList(),
              now: now,
            ),
          );
    });

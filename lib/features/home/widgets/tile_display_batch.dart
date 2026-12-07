import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/database.dart';
import '../../../data/models/record_type.dart';
import '../../../data/models/tile_state.dart';
import '../../../data/providers.dart';
import 'weight_sparkline.dart';

/// A separate, bounded history query: the usual tile query deliberately has
/// only two records, which is not enough to draw a useful history.
final tileWeightTrendRecordsProvider = StreamProvider.autoDispose
    .family<List<CatRecord>, String>(
      (Ref ref, String catId) => ref
          .watch(recordRepositoryProvider)
          .watchRecent(catId, RecordType.weight, limit: 8),
    );

class TileDisplayData {
  const TileDisplayData({
    required this.state,
    this.weightTrend = const <WeightTrendPoint>[],
    this.recordsRevision,
  });

  final TileState state;
  final List<WeightTrendPoint> weightTrend;

  /// Identity of the completed record query, independent of unchanged labels.
  final Object? recordsRevision;
}

/// Layout and values belong to the same cat and become visible together.
class TileDisplayBatch {
  const TileDisplayBatch({required this.tiles, required this.byType});

  final List<Tile> tiles;
  final Map<String, TileDisplayData> byType;
}

/// Waits for all streams before publishing a cat's dashboard. Keeping the last
/// completed batch in the grid lets corresponding value widgets roll together
/// when the next cat is ready, instead of being replaced by loading skeletons.
final tileDisplayBatchProvider = Provider.autoDispose
    .family<AsyncValue<TileDisplayBatch>, String>((Ref ref, String catId) {
      final AsyncValue<List<Tile>> layout = ref.watch(tilesProvider(catId));
      if (layout.hasError) {
        return AsyncError<TileDisplayBatch>(layout.error!, layout.stackTrace!);
      }
      if (!layout.hasValue) return const AsyncLoading<TileDisplayBatch>();

      final List<Tile> tiles = layout.requireValue
          .where(
            (Tile tile) => RecordType.fromStorageKey(tile.recordType) != null,
          )
          .toList(growable: false);
      final Map<RecordType, AsyncValue<List<CatRecord>>> records =
          <RecordType, AsyncValue<List<CatRecord>>>{};
      final Map<RecordType, AsyncValue<ReminderRule?>> rules =
          <RecordType, AsyncValue<ReminderRule?>>{};
      for (final Tile tile in tiles) {
        final RecordType type = RecordType.fromStorageKey(tile.recordType)!;
        final TileKey key = (catId: catId, type: type);
        records[type] = ref.watch(tileRecordsProvider(key));
        rules[type] = ref.watch(tileRuleProvider(key));
      }
      final AsyncValue<List<CatRecord>>? history =
          records.containsKey(RecordType.weight)
          ? ref.watch(tileWeightTrendRecordsProvider(catId))
          : null;
      final List<AsyncValue<Object?>> dependencies = <AsyncValue<Object?>>[
        ...records.values,
        ...rules.values,
        ?history,
      ];
      for (final AsyncValue<Object?> value in dependencies) {
        if (value.hasError) {
          return AsyncError<TileDisplayBatch>(value.error!, value.stackTrace!);
        }
      }
      if (dependencies.any((AsyncValue<Object?> value) => !value.hasValue)) {
        return const AsyncLoading<TileDisplayBatch>();
      }

      final DateTime now = ref.watch(localDayProvider);
      return AsyncData<TileDisplayBatch>(
        TileDisplayBatch(
          tiles: List<Tile>.unmodifiable(tiles),
          byType: Map<String, TileDisplayData>.unmodifiable(<
            String,
            TileDisplayData
          >{
            for (final Tile tile in tiles)
              tile.recordType: TileDisplayData(
                recordsRevision:
                    records[RecordType.fromStorageKey(tile.recordType)!]!
                        .requireValue,
                state: computeTileState(
                  type: RecordType.fromStorageKey(tile.recordType)!,
                  records: records[RecordType.fromStorageKey(tile.recordType)!]!
                      .requireValue,
                  rule: rules[RecordType.fromStorageKey(tile.recordType)!]!
                      .requireValue,
                  now: now,
                ),
                weightTrend: tile.recordType == RecordType.weight.storageKey
                    ? weightTrendPoints(history!.requireValue)
                    : const <WeightTrendPoint>[],
              ),
          }),
        ),
      );
    });

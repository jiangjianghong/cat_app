import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/models/tile_state.dart';
import 'package:cat_app/features/home/widgets/tile_card.dart';
import 'package:cat_app/features/home/widgets/tile_display_batch.dart';
import 'package:cat_app/features/home/widgets/tile_grid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _pendingBatch =
    NotifierProvider<_PendingBatch, AsyncValue<TileDisplayBatch>>(
      _PendingBatch.new,
    );

class _PendingBatch extends Notifier<AsyncValue<TileDisplayBatch>> {
  @override
  AsyncValue<TileDisplayBatch> build() => const AsyncLoading();

  void show(AsyncValue<TileDisplayBatch> batch) => state = batch;
}

TileDisplayBatch batchFor(String catId, double value) => TileDisplayBatch(
  tiles: <Tile>[
    Tile(
      id: '$catId-weight',
      catId: catId,
      recordType: 'weight',
      size: TileSize.wide,
      sortOrder: 0,
      createdAt: 0,
      updatedAt: 0,
    ),
  ],
  byType: <String, TileDisplayData>{
    'weight': TileDisplayData(
      state: TileValue(
        value: value,
        unit: 'kg',
        occurredAt: DateTime(2026, 12, 1),
      ),
    ),
  },
);

void main() {
  testWidgets('切猫保留同类型数字State，等待和失败明确提示且旧批语义退出', (tester) async {
    final container = ProviderContainer(
      overrides: [
        tileDisplayBatchProvider(
          'a',
        ).overrideWith((_) => AsyncData(batchFor('a', 4.2))),
        tileDisplayBatchProvider(
          'b',
        ).overrideWith((ref) => ref.watch(_pendingBatch)),
      ],
    );
    addTearDown(container.dispose);
    String shown = 'a';
    late StateSetter switchCat;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: StatefulBuilder(
                builder: (context, setState) {
                  switchCat = setState;
                  return TileGrid(catId: shown, accent: Colors.orange);
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));
    final original = tester.state(find.byType(TileCard));
    switchCat(() => shown = 'b');
    await tester.pump();
    expect(identical(tester.state(find.byType(TileCard)), original), isTrue);
    expect(tester.widget<TileCard>(find.byType(TileCard)).tile.catId, 'a');
    expect(find.text('正在切换猫咪记录…'), findsOneWidget);
    final hiddenSemantics = tester.widget<ExcludeSemantics>(
      find
          .ancestor(
            of: find.byType(TileCard),
            matching: find.byType(ExcludeSemantics),
          )
          .first,
    );
    expect(hiddenSemantics.excluding, isTrue);
    container
        .read(_pendingBatch.notifier)
        .show(AsyncError(StateError('读取失败'), StackTrace.current));
    await tester.pump();
    expect(find.text('磁贴加载失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(identical(tester.state(find.byType(TileCard)), original), isTrue);
    container.read(_pendingBatch.notifier).show(AsyncData(batchFor('b', 3.6)));
    await tester.pump();
    expect(find.byKey(const ValueKey('tile-batch-status')), findsNothing);
    expect(identical(tester.state(find.byType(TileCard)), original), isTrue);
    final current = tester.widget<TileCard>(find.byType(TileCard));
    expect(current.tile.catId, 'b');
    expect((current.displayData!.state as TileValue).value, 3.6);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
}

import 'dart:async';
import 'dart:typed_data';

import 'package:cat_app/core/theme/app_theme.dart';
import 'package:cat_app/core/widgets/paw_particles.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/models/tile_state.dart';
import 'package:cat_app/data/photo/photo_store.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/features/home/tile_presentation.dart';
import 'package:cat_app/features/home/widgets/tile_card.dart';
import 'package:cat_app/features/home/widgets/tile_grid.dart';
import 'package:cat_app/features/record/record_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Records implements RecordRepository {
  _Records() {
    rows.add(
      _row('initial', 4.2, DateTime.now().subtract(const Duration(days: 1))),
    );
  }

  final changes = StreamController<List<CatRecord>>.broadcast();
  final List<CatRecord> rows = [];
  Completer<void>? gate;
  bool fail = false;
  bool publishOnSave = true;
  int saved = 0;

  static CatRecord _row(String id, double value, DateTime occurredAt) =>
      CatRecord(
        id: id,
        catId: 'cat',
        type: 'weight',
        occurredAt: occurredAt.millisecondsSinceEpoch,
        numValue: value,
        createdAt: occurredAt.millisecondsSinceEpoch,
        updatedAt: occurredAt.millisecondsSinceEpoch,
      );

  void publish() => changes.add(List.of(rows));

  @override
  Stream<List<CatRecord>> watchRecent(
    String catId,
    RecordType type, {
    int limit = 2,
  }) async* {
    yield List.of(rows.take(limit));
    yield* changes.stream.map((rows) => rows.take(limit).toList());
  }

  @override
  Future<CatRecord> add({
    required String catId,
    required RecordType type,
    required DateTime occurredAt,
    double? numValue,
    String? textValue,
    Map<String, Object?>? extra,
    List<String>? photoPaths,
  }) async {
    await gate?.future;
    if (fail) throw StateError('storage failed');
    final row = _row('saved-${++saved}', numValue!, occurredAt);
    rows.insert(0, row);
    if (publishOnSave) publish();
    return row;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Photos implements PhotoStore {
  @override
  Future<List<String>> commit(Iterable<PendingPhoto> photos) async => [];
  @override
  Future<Uint8List?> readBytes(String relativePath) async => null;
  @override
  Future<void> delete(String relativePath) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Records records;
  late ProviderContainer container;
  late StreamController<List<Tile>> tileChanges;
  late bool sheetFinished;

  setUp(() {
    records = _Records();
    tileChanges = StreamController<List<Tile>>.broadcast();
    sheetFinished = false;
    container = ProviderContainer(
      overrides: [
        recordRepositoryProvider.overrideWithValue(records),
        photoStoreProvider.overrideWithValue(_Photos()),
        tilesProvider('cat').overrideWith((_) async* {
          yield [
            const Tile(
              id: 'tile',
              catId: 'cat',
              recordType: 'weight',
              size: TileSize.wide,
              sortOrder: 0,
              createdAt: 0,
              updatedAt: 0,
            ),
          ];
          yield* tileChanges.stream;
        }),
        tileRuleProvider((
          catId: 'cat',
          type: RecordType.weight,
        )).overrideWith((_) => Stream.value(null)),
      ],
    );
  });

  double shown(WidgetTester tester) =>
      (tester.widget<TileCard>(find.byType(TileCard)).displayData!.state
              as TileValue)
          .value;

  Future<void> pumpUntil(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 60 && !ready(); i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(ready(), isTrue);
  }

  Future<void> mount(
    WidgetTester tester, {
    bool reduced = false,
    ValueNotifier<bool>? motionPreference,
  }) async {
    // Close async* sources before the binding disposes this test's fake clock.
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      final closed = Future.wait([
        records.changes.close(),
        tileChanges.close(),
      ]);
      await tester.pump();
      await closed;
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(
            brightness: Brightness.light,
            accent: Colors.orange,
          ),
          builder: (context, child) {
            Widget adapt(bool disabled) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: disabled),
              child: child!,
            );
            if (motionPreference == null) return adapt(reduced);
            return ValueListenableBuilder<bool>(
              valueListenable: motionPreference,
              builder: (_, disabled, _) => adapt(disabled),
            );
          },
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: SizedBox(
                  width: 320,
                  child: TileGrid(
                    catId: 'cat',
                    accent: Colors.orange,
                    onOpenRecord:
                        ({required catId, required type, required sourceRect}) {
                          unawaited(
                            showRecordSheet(
                              context,
                              catId: catId,
                              type: type,
                              sourceRect: sourceRect,
                            ).whenComplete(() => sheetFinished = true),
                          );
                        },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await pumpUntil(tester, () => find.byType(TileCard).evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byType(TileCard));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(find.widgetWithText(FilledButton, '保存'));
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pump();
    await tester.pump();
  }

  Finder rolling() => find.descendant(
    of: find.byType(TileGrid),
    matching: find.byKey(const ValueKey<String>('rolling-text-paint')),
  );

  testWidgets('保存流先到仍保留旧值，弹层退出后才滚动，实际滚完后才出爪印', (tester) async {
    await mount(tester);
    expect(shown(tester), 4.2);
    await save(tester);
    expect(records.saved, 1);
    expect(container.read(tilePresentationProvider).isHeld('cat'), isTrue);
    await tester.pump(const Duration(milliseconds: 80));
    expect(shown(tester), 4.2);
    expect(find.byType(RecordSheet), findsOneWidget);
    expect(rolling(), findsNothing);
    expect(find.byType(PawParticles), findsNothing);

    final route = ModalRoute.of(tester.element(find.byType(RecordSheet)))!;
    await pumpUntil(tester, () => !route.isCurrent);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(RecordSheet), findsOneWidget);
    expect(
      shown(tester),
      4.2,
      reason: 'reverse transition still owns the snapshot',
    );
    await pumpUntil(tester, () => find.byType(RecordSheet).evaluate().isEmpty);
    await pumpUntil(tester, () => shown(tester) == 4.0);
    expect(container.read(tilePresentationProvider).isHeld('cat'), isFalse);
    expect(rolling(), findsWidgets);
    expect(find.byType(PawParticles), findsNothing);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(rolling(), findsWidgets);
    expect(find.byType(PawParticles), findsNothing);
    await tester.pump(const Duration(milliseconds: 140));
    await tester.pump();
    expect(rolling(), findsNothing);
    expect(find.byType(PawParticles), findsOneWidget);
    expect(
      tester.widget<PawParticles>(find.byType(PawParticles)).duration,
      const Duration(milliseconds: 260),
    );
    await tester.pump(const Duration(milliseconds: 280));
    await tester.pump();
    expect(find.byType(PawParticles), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('慢记录流必须实际到达并滚完，不能按定时器提前出爪印', (tester) async {
    records.publishOnSave = false;
    await mount(tester);
    await save(tester);
    await pumpUntil(tester, () => find.byType(RecordSheet).evaluate().isEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(shown(tester), 4.2);
    expect(find.byType(PawParticles), findsNothing);
    records.publish();
    await pumpUntil(tester, () => shown(tester) == 4.0);
    expect(rolling(), findsWidgets);
    expect(find.byType(PawParticles), findsNothing);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump();
    expect(find.byType(PawParticles), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('失败立即释放展示锁，草稿可留且外部新数据继续展示', (tester) async {
    records.fail = true;
    await mount(tester);
    await save(tester);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('保存失败，请重试'), findsOneWidget);
    expect(container.read(tilePresentationProvider).isHeld('cat'), isFalse);
    records.rows.insert(0, _Records._row('external', 4.8, DateTime.now()));
    records.publish();
    await pumpUntil(tester, () => shown(tester) == 4.8);
    expect(find.byType(RecordSheet), findsOneWidget);
    expect(find.byType(PawParticles), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('新记录未改变显示数字时无需虚构滚动或永久等待', (tester) async {
    records.rows[0] = _Records._row(
      'initial',
      4.0,
      DateTime.now().subtract(const Duration(days: 1)),
    );
    await mount(tester);
    await save(tester);
    await pumpUntil(tester, () => find.byType(RecordSheet).evaluate().isEmpty);
    await pumpUntil(
      tester,
      () => find.byType(PawParticles).evaluate().isNotEmpty,
    );
    expect(shown(tester), 4.0);
    expect(rolling(), findsNothing);
    expect(container.read(tilePresentationProvider).isHeld('cat'), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('提交中取消会释放锁，迟到的保存结果不能出爪印', (tester) async {
    records.gate = Completer<void>();
    await mount(tester);
    await save(tester);
    expect(container.read(tilePresentationProvider).isHeld('cat'), isTrue);
    Navigator.of(tester.element(find.byType(RecordSheet))).pop();
    await pumpUntil(tester, () => find.byType(RecordSheet).evaluate().isEmpty);
    await tester.pump();
    expect(container.read(tilePresentationProvider).isHeld('cat'), isFalse);
    records.gate!.complete();
    await pumpUntil(tester, () => shown(tester) == 4.0);
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(PawParticles), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('减弱动画保存后立即释放且不等待滚动或粒子', (tester) async {
    await mount(tester, reduced: true);
    await save(tester);
    await tester.pump();
    await tester.pump();
    expect(find.byType(RecordSheet), findsNothing);
    expect(container.read(tilePresentationProvider).isHeld('cat'), isFalse);
    await pumpUntil(tester, () => shown(tester) == 4.0);
    expect(rolling(), findsNothing);
    expect(find.byType(PawParticles), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('滚动中仅移除来源磁贴会取消等待且不出爪印', (tester) async {
    await mount(tester);
    await save(tester);
    await pumpUntil(tester, () => find.byType(RecordSheet).evaluate().isEmpty);
    await pumpUntil(tester, () => shown(tester) == 4.0);
    expect(rolling(), findsWidgets);
    expect(sheetFinished, isFalse);
    tileChanges.add([]);
    await pumpUntil(tester, () => find.byType(TileCard).evaluate().isEmpty);
    await pumpUntil(tester, () => sheetFinished);
    expect(find.byType(TileGrid), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(PawParticles), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('数字滚动中切换减弱动画会完成等待且不出爪印', (tester) async {
    final preference = ValueNotifier(false);
    await mount(tester, motionPreference: preference);
    await save(tester);
    await pumpUntil(tester, () => find.byType(RecordSheet).evaluate().isEmpty);
    await pumpUntil(tester, () => shown(tester) == 4.0);
    expect(rolling(), findsWidgets);
    expect(sheetFinished, isFalse);
    preference.value = true;
    await tester.pump();
    await pumpUntil(tester, () => sheetFinished);
    expect(rolling(), findsNothing);
    expect(container.read(tilePresentationProvider).isHeld('cat'), isFalse);
    expect(find.byType(PawParticles), findsNothing);
    expect(tester.takeException(), isNull);
    preference.dispose();
  });
}

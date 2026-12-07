import 'dart:async';
import 'dart:math' as math;

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/features/cat/cat_profile_page.dart';
import 'package:cat_app/features/cat/cat_profile_providers.dart';
import 'package:cat_app/features/cat/widgets/record_timeline.dart';
import 'package:cat_app/features/detail/record_type_detail_page.dart';
import 'package:cat_app/features/settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_preferences.dart';
import '../helpers/test_db.dart';

void main() {
  for (final profile in [true, false]) {
    testWidgets('${profile ? '档案时间线' : '单类型历史'}续载等待期间保留旧行与滚动位置', (
      tester,
    ) async {
      final now = DateTime(2026, 9, 8, 12);
      final db = createTestDatabase();
      final cat = Cat(
        id: 'pagination-cat',
        name: '续载测试猫',
        gender: Gender.unknown,
        isNeutered: false,
        themeColorIndex: 0,
        sortOrder: 0,
        createdAt: now.millisecondsSinceEpoch,
        updatedAt: now.millisecondsSinceEpoch,
      );
      final rows = List.generate(50, (index) {
        final at = now.subtract(Duration(hours: index)).millisecondsSinceEpoch;
        return CatRecord(
          id: 'record-$index',
          catId: cat.id,
          type: RecordType.bath.storageKey,
          occurredAt: at,
          extraJson: '{"note":"保留记录 $index"}',
          createdAt: at,
          updatedAt: at,
        );
      });
      final repository = _DelayedHistoryRepository(db, rows);
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          appSettingsRepositoryProvider.overrideWithValue(
            MemoryAppSettingsRepository(),
          ),
          recordRepositoryProvider.overrideWithValue(repository),
          catProvider(cat.id).overrideWith((_) => Stream.value(cat)),
          historyNowProvider.overrideWithValue(now),
        ],
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        repository.close();
        await db.close();
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: profile
                ? CatProfilePage(catId: cat.id)
                : RecordTypeDetailPage(catId: cat.id, type: RecordType.bath),
          ),
        ),
      );
      await _flushFrames(tester);
      final timeline = find.byType(RecordTimeline);
      await tester.scrollUntilVisible(
        timeline,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await _flushFrames(tester);
      final initial = tester.widget<RecordTimeline>(timeline).window;
      expect(initial.records, hasLength(40));
      expect(initial.hasMore, isTrue);

      final scroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      final position = scroll.position;
      expect(position.maxScrollExtent, greaterThan(800));
      position.jumpTo(math.max(500, position.maxScrollExtent - 200));
      // The first jump refines the lazy sliver's estimated extent and may
      // start boundary correction. Let that settle while query 81 is pending;
      // replacing the old rows would already have clamped this offset to zero.
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(seconds: 1));
      await _flushFrames(tester);
      final pixelsBeforeLoading = position.pixels;
      expect(pixelsBeforeLoading, greaterThan(500));
      await _flushFrames(tester);

      expect(repository.requestedLimits, [41, 81]);
      expect(timeline, findsOneWidget);
      final waiting = tester.widget<RecordTimeline>(timeline).window;
      expect(waiting.records, hasLength(40));
      expect(
        waiting.records.map((record) => record.recordId),
        initial.records.map((record) => record.recordId),
      );
      expect(position.pixels, closeTo(pixelsBeforeLoading, 1));

      repository.releaseNextWindow();
      await _flushFrames(tester);
      final loaded = tester.widget<RecordTimeline>(timeline).window;
      expect(loaded.records, hasLength(50));
      expect(loaded.hasMore, isFalse);
      expect(
        loaded.records.map((record) => record.recordId).toSet(),
        hasLength(50),
      );
      expect(position.pixels, closeTo(pixelsBeforeLoading, 1));
      expect(tester.takeException(), isNull);
    });
  }
}

Future<void> _flushFrames(WidgetTester tester) async {
  for (var frame = 0; frame < 4; frame++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Keep the second query pending long enough for a real loading-frame layout.
class _DelayedHistoryRepository extends RecordRepository {
  _DelayedHistoryRepository(super.db, this.rows);

  final List<CatRecord> rows;
  final List<int> requestedLimits = [];
  final StreamController<List<CatRecord>> _nextWindow = StreamController();
  int? _nextLimit;

  Stream<List<CatRecord>> _watchWindow(int limit) {
    requestedLimits.add(limit);
    if (limit == 41) return Stream.value(rows.take(limit).toList());
    _nextLimit = limit;
    return _nextWindow.stream;
  }

  @override
  Stream<List<CatRecord>> watchTimeline(String catId, {int limit = 40}) =>
      _watchWindow(limit);

  @override
  Stream<List<CatRecord>> watchTypeHistory(
    String catId,
    RecordType type, {
    int limit = 40,
  }) => _watchWindow(limit);

  @override
  Stream<List<CatRecord>> watchRange(
    String catId,
    RecordType type, {
    DateTime? startInclusive,
    DateTime? endExclusive,
  }) => Stream.value(const []);

  void releaseNextWindow() {
    _nextWindow.add(rows.take(_nextLimit!).toList());
  }

  void close() => unawaited(_nextWindow.close());
}

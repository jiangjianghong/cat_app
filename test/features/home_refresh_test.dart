import 'dart:async';

import 'package:cat_app/app/app.dart';
import 'package:cat_app/core/widgets/cat_refresh_indicator.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/features/home/widgets/tile_display_batch.dart';
import 'package:cat_app/features/settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_preferences.dart';
import '../helpers/test_db.dart';

void main() {
  testWidgets('首页刷新等待记录、规则和独立体重趋势全部就绪', (tester) async {
    final db = createTestDatabase();
    await CatRepository(db).create(name: '刷新验收猫');
    addTearDown(db.close);
    var refreshing = false;
    final recordsGate = Completer<void>();
    final rulesGate = Completer<void>();
    final historyGate = Completer<void>();
    var recordsReads = 0;
    var rulesReads = 0;
    var historyReads = 0;

    Stream<List<CatRecord>> records() async* {
      recordsReads++;
      if (refreshing) await recordsGate.future;
      yield const <CatRecord>[];
    }

    Stream<ReminderRule?> rules() async* {
      rulesReads++;
      if (refreshing) await rulesGate.future;
      yield null;
    }

    Stream<List<CatRecord>> history() async* {
      historyReads++;
      if (refreshing) await historyGate.future;
      yield const <CatRecord>[];
    }

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          appSettingsRepositoryProvider.overrideWithValue(
            MemoryAppSettingsRepository(),
          ),
          tileRecordsProvider.overrideWith((ref, key) => records()),
          tileRuleProvider.overrideWith((ref, key) => rules()),
          tileWeightTrendRecordsProvider.overrideWith((ref, key) => history()),
        ],
        child: const CatApp(),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    final beforeRecords = recordsReads;
    final beforeRules = rulesReads;
    final beforeHistory = historyReads;
    refreshing = true;
    var completed = false;
    final refresh = tester
        .widget<CatRefreshIndicator>(find.byType(CatRefreshIndicator))
        .onRefresh()
        .then((_) => completed = true);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(recordsReads, greaterThan(beforeRecords));
    expect(rulesReads, greaterThan(beforeRules));
    expect(historyReads, greaterThan(beforeHistory));
    expect(completed, isFalse);
    historyGate.complete();
    await tester.pump();
    expect(completed, isFalse);
    recordsGate.complete();
    await tester.pump();
    expect(completed, isFalse);
    rulesGate.complete();
    await tester.pump();
    // The refreshed cat/layout queries use a real native database. Let their
    // I/O finish outside the fake frame clock, rather than assuming two frames.
    await tester.runAsync(() => refresh.timeout(const Duration(seconds: 3)));
    await tester.pump();
    expect(completed, isTrue);
    await refresh;
    expect(tester.takeException(), isNull);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}

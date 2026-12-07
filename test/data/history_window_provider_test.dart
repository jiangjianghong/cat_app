import 'dart:async';

import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/features/cat/cat_profile_providers.dart';
import 'package:cat_app/features/detail/record_type_detail_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_db.dart';

void main() {
  test('自动窗口在1000停止，显式继续且猫咪与类型相互隔离', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final subscription = container.listen(
      catTimelineLimitProvider('a'),
      (_, _) {},
    );
    addTearDown(subscription.close);
    final controller = container.read(catTimelineLimitProvider('a').notifier);
    expect(container.read(catTimelineLimitProvider('a')), 40);
    for (var i = 0; i < 100; i++) {
      controller.loadMore();
    }
    expect(container.read(catTimelineLimitProvider('a')), 1000);
    controller.loadMore();
    expect(container.read(catTimelineLimitProvider('a')), 1000);
    controller.loadMore(explicit: true);
    expect(container.read(catTimelineLimitProvider('a')), 1040);
    expect(container.read(catTimelineLimitProvider('b')), 40);
    expect(
      container.read(
        recordTypeHistoryLimitProvider((catId: 'a', type: RecordType.weight)),
      ),
      40,
    );
  });

  test('增长窗口无重复且插入新记录后保持响应式，不串猫或类型', () async {
    final db = createTestDatabase();
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    final cat = await container.read(catRepositoryProvider).create(name: '咕噜');
    final other = await container
        .read(catRepositoryProvider)
        .create(name: '黑炭');
    final records = container.read(recordRepositoryProvider);
    for (var i = 0; i < 45; i++) {
      await records.add(
        catId: cat.id,
        type: RecordType.bath,
        occurredAt: DateTime(2026, 8, 1, 0, i),
      );
    }
    await records.add(
      catId: other.id,
      type: RecordType.weight,
      occurredAt: DateTime(2026, 9, 1),
      numValue: 5,
    );
    final subscription = container.listen(
      catTimelineProvider(cat.id),
      (_, _) {},
    );
    addTearDown(subscription.close);
    var window = await container.read(catTimelineProvider(cat.id).future);
    expect(window.records, hasLength(40));
    expect(window.hasMore, isTrue);
    container.read(catTimelineLimitProvider(cat.id).notifier).loadMore();
    window = await container.read(catTimelineProvider(cat.id).future);
    expect(window.records, hasLength(45));
    expect(window.hasMore, isFalse);
    expect(window.records.map((r) => r.recordId).toSet(), hasLength(45));
    final change = Completer<HistoryWindow>();
    final changeSub = container.listen(catTimelineProvider(cat.id), (_, next) {
      if (!change.isCompleted && next.value?.records.length == 46) {
        change.complete(next.requireValue);
      }
    });
    addTearDown(changeSub.close);
    await records.add(
      catId: cat.id,
      type: RecordType.weight,
      occurredAt: DateTime(2026, 9, 2),
      numValue: 4.2,
    );
    final updated = await container
        .read(recordRepositoryProvider)
        .watchTimeline(cat.id, limit: 81)
        .first;
    expect(updated, hasLength(46));
    expect(
      (await change.future.timeout(const Duration(seconds: 5))).records,
      hasLength(46),
    );
    final typeKey = (catId: cat.id, type: RecordType.weight);
    final typeSub = container.listen(
      recordTypeHistoryProvider(typeKey),
      (_, _) {},
    );
    addTearDown(typeSub.close);
    final weights = await container.read(
      recordTypeHistoryProvider(typeKey).future,
    );
    expect(weights.records, hasLength(1));
    expect(weights.records.single.primarySummary, contains('4.2'));
  });
}

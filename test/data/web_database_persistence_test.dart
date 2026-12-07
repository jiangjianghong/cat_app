@TestOn('browser')
library;

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/db/web_database_options.dart';
import 'package:cat_app/data/models/record_draft.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/photo/photo_store_web.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/data/services/record_submission_service.dart';
import 'package:drift/wasm.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

/// Flutter serves browser test resources from test/, not web/. Before this
/// test, stage web/sqlite3.wasm and web/drift_worker.js at test/; remove those
/// copies afterwards. The production options and worker are used unchanged.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('真实 Web 数据库关闭并重开后保留猫咪与无照片记录', () async {
    final name =
        'cat_app_persistence_test_${const Uuid().v4().replaceAll('-', '_')}';
    final options = persistentWebDatabaseOptions();
    AppDatabase? current;
    try {
      current = AppDatabase(driftDatabase(name: name, web: options));
      final cat = await CatRepository(current).create(name: '持久化验收猫');
      final occurredAt = DateTime(2026, 12, 1, 12);
      final record =
          await RecordSubmissionService(
            RecordRepository(current),
            WebPhotoStore(),
          ).submit(
            RecordDraft.initial(
              catId: cat.id,
              type: RecordType.weight,
              now: occurredAt,
            ).copyWith(numValue: 4.2),
          );
      await current.close();
      current = null;

      current = AppDatabase(driftDatabase(name: name, web: options));
      final reopenedCat = await CatRepository(current).getById(cat.id);
      final reopenedRecords = await RecordRepository(
        current,
      ).watchRecent(cat.id, RecordType.weight).first;

      expect(reopenedCat?.name, '持久化验收猫');
      expect(reopenedRecords, hasLength(1));
      expect(reopenedRecords.single.id, record.id);
      expect(reopenedRecords.single.numValue, 4.2);
      expect(
        reopenedRecords.single.occurredAt,
        occurredAt.millisecondsSinceEpoch,
      );
    } finally {
      await current?.close();
      final probe = await WasmDatabase.probe(
        sqlite3Uri: options.sqlite3Wasm,
        driftWorkerUri: options.driftWorker,
        databaseName: name,
      );
      for (final database in probe.existingDatabases) {
        if (database.$2 == name) await probe.deleteDatabase(database);
      }
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}

import 'package:cat_app/data/db/web_database_options.dart';
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('production web options reject and close a nonpersistent fallback', () {
    final executor = _CloseTrackingExecutor();
    final missing = <MissingBrowserFeature>{MissingBrowserFeature.indexedDb};
    final result = WasmDatabaseResult(
      DatabaseConnection(executor),
      WasmStorageImplementation.inMemory,
      missing,
    );

    expect(
      () => persistentWebDatabaseOptions().onResult!(result),
      throwsA(
        isA<WebPersistenceUnavailable>()
            .having((error) => error.message, 'guidance', contains('IndexedDB'))
            .having((error) => error.missingFeatures, 'features', missing),
      ),
    );
    expect(executor.closed, isTrue);
  });

  for (final storage in WasmStorageImplementation.values) {
    if (storage == WasmStorageImplementation.inMemory) continue;
    test('production web options retain persistent $storage', () async {
      final executor = _CloseTrackingExecutor();
      final connection = DatabaseConnection(executor);
      final result = WasmDatabaseResult(
        connection,
        storage,
        <MissingBrowserFeature>{MissingBrowserFeature.sharedArrayBuffers},
      );

      persistentWebDatabaseOptions().onResult!(result);

      expect(executor.closed, isFalse);
      await connection.close();
    });
  }
}

class _CloseTrackingExecutor extends QueryExecutor {
  bool closed = false;

  @override
  Future<void> close() async => closed = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

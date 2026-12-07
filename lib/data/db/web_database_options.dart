import 'dart:async';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

/// Opening an ephemeral database must never look like a successful local save.
class WebPersistenceUnavailable implements Exception {
  WebPersistenceUnavailable(Set<MissingBrowserFeature> missingFeatures)
    : missingFeatures = Set<MissingBrowserFeature>.unmodifiable(
        missingFeatures,
      );

  final Set<MissingBrowserFeature> missingFeatures;

  String get message => '当前浏览器无法保存本地资料。请在允许 IndexedDB 或 OPFS 存储的浏览器中打开，然后重试。';

  @override
  String toString() =>
      'WebPersistenceUnavailable: $message 缺少功能：${missingFeatures.join(', ')}';
}

/// Share the production callback with tests so they exercise the actual gate.
DriftWebOptions persistentWebDatabaseOptions() => DriftWebOptions(
  sqlite3Wasm: Uri.parse('sqlite3.wasm'),
  driftWorker: Uri.parse('drift_worker.js'),
  onResult: (WasmDatabaseResult result) {
    if (result.chosenImplementation != WasmStorageImplementation.inMemory) {
      return;
    }
    unawaited(_closeRejectedConnection(result.resolvedExecutor));
    throw WebPersistenceUnavailable(result.missingFeatures);
  },
);

Future<void> _closeRejectedConnection(DatabaseConnection connection) async {
  try {
    await connection.close();
  } catch (_) {
    // Cleanup failure must not hide the reason persistence was rejected.
  }
}

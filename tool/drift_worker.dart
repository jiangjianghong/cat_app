import 'package:drift/wasm.dart';

/// Rebuild web/drift_worker.js after updating Drift or sqlite3 dependencies.
void main() {
  WasmDatabase.workerMainForOpen();
}

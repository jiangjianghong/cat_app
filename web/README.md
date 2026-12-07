# Web database assets

`AppDatabase` passes these relative URLs to `DriftWebOptions`. Keep both files
beside `index.html` when deploying the Flutter Web build, including deployments
under a path prefix.

- `drift_worker.js` is compiled from `tool/drift_worker.dart` using the project's
  locked dependencies (Drift 2.34.3 and sqlite3 3.5.1).
- `sqlite3.wasm` is the official binary bundled in the Drift 2.34.3 package at
  `extension/devtools/build/sqlite3.wasm`. Its SHA-256 is
  `41cf968998241465d8b1dfffb1eb60dd10c35de5022a3647e14174ea3af84143`.
  It reports SQLite 3.53.3. A Dart-to-JavaScript probe using sqlite3 3.5.1 verified
  module loading, an in-memory virtual file system, table creation and row
  insertion/query.

After changing Drift or sqlite3, validate the wasm compatibility and rebuild the
worker from the project directory:

```sh
dart compile js -O4 --no-source-maps tool/drift_worker.dart -o web/drift_worker.js
```

The server should serve `.wasm` files with `Content-Type: application/wasm`.
Drift selects an available browser persistence backend; opening the deployed app
and confirming a saved cat survives a reload is the final deployment smoke test.

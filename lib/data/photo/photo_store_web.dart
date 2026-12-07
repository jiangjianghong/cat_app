import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:idb_shim/idb_browser.dart';
import 'package:uuid/uuid.dart';

import 'pending_photo.dart';
import 'photo_store_api.dart';

class WebPhotoStore implements PhotoStore {
  WebPhotoStore({ImagePicker? picker, Uuid? uuid, IdbFactory? factory})
    : _picker = picker ?? ImagePicker(),
      _uuid = uuid ?? const Uuid(),
      _resolveFactory = factory == null
          ? _nativeFactory
          : (() => factory);

  final ImagePicker _picker;
  final Uuid _uuid;
  final IdbFactory Function() _resolveFactory;

  static IdbFactory _nativeFactory() => idbFactoryNative;

  // Keep new files out of a startup sweep based on an older DB snapshot.
  final Set<String> _sessionPaths = <String>{};

  Future<Database> _database() => _resolveFactory().open(
    'cat_app_photos',
    version: 1,
    onUpgradeNeeded: (VersionChangeEvent event) {
      event.database.createObjectStore('photos');
    },
  );

  @override
  Future<List<PendingPhoto>> pickGallery({required int maxCount}) async {
    if (maxCount <= 0) return const <PendingPhoto>[];
    final List<XFile> files = await _picker.pickMultiImage(limit: maxCount);
    return <PendingPhoto>[
      for (final XFile file in files.take(maxCount))
        PendingPhoto(sourceName: file.name, bytes: await file.readAsBytes()),
    ];
  }

  @override
  Future<PendingPhoto?> pickCamera() async => null;

  @override
  Future<Uint8List?> readBytes(String relativePath) async {
    if (!_isPhotoPath(relativePath)) return null;
    final Database db = await _database();
    try {
      final Transaction txn = db.transaction('photos', idbModeReadOnly);
      return (await txn.objectStore('photos').getObject(relativePath))
          as Uint8List?;
    } finally {
      db.close();
    }
  }

  @override
  Future<List<String>> commit(Iterable<PendingPhoto> photos) async {
    // A record without photos must not require the separate photo database.
    if (photos.isEmpty) return const <String>[];
    final Database db = await _database();
    final List<String> paths = <String>[];
    Transaction? txn;
    try {
      final List<(String, Uint8List)> prepared = <(String, Uint8List)>[
        for (final PendingPhoto photo in photos)
          ('photos/${_uuid.v4()}.jpg', compressPhotoBytes(photo.bytes)),
      ];
      txn = db.transaction('photos', idbModeReadWrite);
      final ObjectStore store = txn.objectStore('photos');
      for (final (String path, Uint8List bytes) in prepared) {
        _sessionPaths.add(path);
        paths.add(path);
        await store.put(bytes, path);
      }
      await txn.completed;
      return paths;
    } catch (_) {
      if (txn != null) {
        try {
          txn.abort();
        } catch (_) {
          // Transaction may already be inactive/aborted.
        }
        try {
          await txn.completed;
        } catch (_) {
          // Swallow the expected abort error so the original error rethrows.
        }
      }
      _sessionPaths.removeAll(paths);
      rethrow;
    } finally {
      db.close();
    }
  }

  @override
  Future<void> delete(String relativePath) async {
    if (!_isPhotoPath(relativePath)) return;
    final Database db = await _database();
    try {
      final Transaction txn = db.transaction('photos', idbModeReadWrite);
      await txn.objectStore('photos').delete(relativePath);
      await txn.completed;
      _sessionPaths.remove(relativePath);
    } finally {
      db.close();
    }
  }

  @override
  Future<void> deleteMany(Iterable<String> relativePaths) async {
    for (final String path in relativePaths) {
      try {
        await delete(path);
      } catch (_) {
        // Continue deleting remaining entries; startup orphan sweep retries.
      }
    }
  }

  @override
  Future<void> cleanOrphans(Set<String> referencedPaths) async {
    final Database db = await _database();
    try {
      final Transaction txn = db.transaction('photos', idbModeReadWrite);
      final ObjectStore store = txn.objectStore('photos');
      final List<dynamic> keys = await store.getAllKeys();
      for (final dynamic key in keys) {
        if (key is String &&
            !referencedPaths.contains(key) &&
            !_sessionPaths.contains(key)) {
          await store.delete(key);
        }
      }
      await txn.completed;
    } finally {
      db.close();
    }
  }
}

// Match the native store's single-file logical path boundary on every platform.
bool _isPhotoPath(String path) {
  if (!path.startsWith('photos/')) return false;
  final String name = path.substring('photos/'.length);
  return name.isNotEmpty &&
      name == name.trim() &&
      !name.endsWith('.') &&
      !RegExp(r'[/\\\x00-\x1f<>:"|?*]').hasMatch(name) &&
      !RegExp(
        r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)',
        caseSensitive: false,
      ).hasMatch(name);
}

PhotoStore createPhotoStore() => WebPhotoStore();

import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:idb_shim/idb_browser.dart';
import 'package:uuid/uuid.dart';

import 'pending_photo.dart';
import 'photo_store_api.dart';

class WebPhotoStore implements PhotoStore {
  WebPhotoStore({ImagePicker? picker, Uuid? uuid})
      : _picker = picker ?? ImagePicker(),
        _uuid = uuid ?? const Uuid();

  final ImagePicker _picker;
  final Uuid _uuid;

  Future<Database> _database() => idbFactoryBrowser.open(
        'cat_app_photos',
        version: 1,
        onUpgradeNeeded: (VersionChangeEvent event) {
          event.database.createObjectStore('photos');
        },
      );

  @override
  Future<List<PendingPhoto>> pickGallery({required int maxCount}) async {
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
    final Database db = await _database();
    try {
      final Transaction txn = db.transaction('photos', idbModeReadOnly);
      return (await txn.objectStore('photos').getObject(relativePath)) as Uint8List?;
    } finally {
      db.close();
    }
  }

  @override
  Future<List<String>> commit(Iterable<PendingPhoto> photos) async {
    final Database db = await _database();
    final List<String> paths = <String>[];
    try {
      final Transaction txn = db.transaction('photos', idbModeReadWrite);
      final ObjectStore store = txn.objectStore('photos');
      for (final PendingPhoto photo in photos) {
        final String path = 'photos/${_uuid.v4()}.jpg';
        await store.put(compressPhotoBytes(photo.bytes), path);
        paths.add(path);
      }
      await txn.completed;
      return paths;
    } catch (_) {
      await deleteMany(paths);
      rethrow;
    } finally {
      db.close();
    }
  }

  @override
  Future<void> delete(String relativePath) async {
    final Database db = await _database();
    try {
      final Transaction txn = db.transaction('photos', idbModeReadWrite);
      await txn.objectStore('photos').delete(relativePath);
      await txn.completed;
    } finally {
      db.close();
    }
  }

  @override
  Future<void> deleteMany(Iterable<String> relativePaths) async {
    for (final String path in relativePaths) {
      await delete(path);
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
        if (key is String && !referencedPaths.contains(key)) await store.delete(key);
      }
      await txn.completed;
    } finally {
      db.close();
    }
  }
}

PhotoStore createPhotoStore() => WebPhotoStore();

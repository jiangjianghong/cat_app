import 'dart:io';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'pending_photo.dart';
import 'photo_store_api.dart';

class LocalPhotoStore implements PhotoStore {
  LocalPhotoStore({
    ImagePicker? picker,
    Uuid? uuid,
    Future<Directory> Function()? documentsDirectory,
  }) : _picker = picker ?? ImagePicker(),
       _uuid = uuid ?? const Uuid(),
       _documentsDirectory =
           documentsDirectory ?? getApplicationDocumentsDirectory;

  final ImagePicker _picker;
  final Uuid _uuid;
  final Future<Directory> Function() _documentsDirectory;

  // Startup reference snapshots can precede an in-flight commit's DB write.
  // UUID paths made by this store stay protected until a later app session.
  final Set<String> _sessionPaths = <String>{};

  Future<Directory> _directory() async {
    final Directory root = await _documentsDirectory();
    final Directory photos = Directory(p.join(root.path, 'photos'));
    if (!photos.existsSync()) await photos.create(recursive: true);
    return photos;
  }

  @override
  Future<List<PendingPhoto>> pickGallery({required int maxCount}) async {
    if (maxCount <= 0) return const <PendingPhoto>[];
    final List<XFile> files = await _picker.pickMultiImage(limit: maxCount);
    final List<PendingPhoto> result = <PendingPhoto>[];
    for (final XFile file in files.take(maxCount)) {
      result.add(
        PendingPhoto(sourceName: file.name, bytes: await file.readAsBytes()),
      );
    }
    return result;
  }

  @override
  Future<PendingPhoto?> pickCamera() async {
    if (!_picker.supportsImageSource(ImageSource.camera)) return null;
    final XFile? file = await _picker.pickImage(source: ImageSource.camera);
    if (file == null) return null;
    return PendingPhoto(sourceName: file.name, bytes: await file.readAsBytes());
  }

  @override
  Future<Uint8List?> readBytes(String relativePath) async {
    final String? name = _photoFileName(relativePath);
    if (name == null) return null;
    final File file = File(p.join((await _directory()).path, name));
    return file.existsSync() ? file.readAsBytes() : null;
  }

  @override
  Future<List<String>> commit(Iterable<PendingPhoto> photos) async {
    if (photos.isEmpty) return const <String>[];
    final List<Uint8List> encoded = <Uint8List>[
      for (final PendingPhoto photo in photos) compressPhotoBytes(photo.bytes),
    ];
    final Directory directory = await _directory();
    final List<String> paths = <String>[];
    try {
      for (final Uint8List bytes in encoded) {
        final String name = '${_uuid.v4()}.jpg';
        final String relativePath = 'photos/$name';
        final File file = File(p.join(directory.path, name));
        _sessionPaths.add(relativePath);
        paths.add(relativePath);
        await file.writeAsBytes(bytes, flush: true);
      }
      return paths;
    } catch (_) {
      try {
        await deleteMany(paths);
      } catch (_) {
        // Never mask the original commit error with cleanup failures.
      }
      rethrow;
    }
  }

  @override
  Future<void> delete(String relativePath) async {
    final String? name = _photoFileName(relativePath);
    if (name == null) return;
    final File file = File(p.join((await _directory()).path, name));
    if (file.existsSync()) await file.delete();
    _sessionPaths.remove(relativePath);
  }

  @override
  Future<void> deleteMany(Iterable<String> relativePaths) async {
    for (final String path in relativePaths) {
      try {
        await delete(path);
      } catch (_) {
        // Continue deleting remaining files; startup orphan sweep retries.
      }
    }
  }

  @override
  Future<void> cleanOrphans(Set<String> referencedPaths) async {
    final Directory directory = await _directory();
    if (!directory.existsSync()) return;
    await for (final FileSystemEntity entity in directory.list()) {
      if (entity is! File) continue;
      final String relative = 'photos/${p.basename(entity.path)}';
      if (!referencedPaths.contains(relative) &&
          !_sessionPaths.contains(relative)) {
        try {
          await entity.delete();
        } catch (_) {
          // A locked or concurrently removed file must not abort the sweep.
        }
      }
    }
  }
}

// Stored paths are logical keys, never filesystem paths from a record payload.
String? _photoFileName(String path) {
  if (!path.startsWith('photos/')) return null;
  final String name = path.substring('photos/'.length);
  if (name.isEmpty ||
      name != name.trim() ||
      name.endsWith('.') ||
      RegExp(r'[/\\\x00-\x1f<>:"|?*]').hasMatch(name) ||
      RegExp(
        r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)',
        caseSensitive: false,
      ).hasMatch(name)) {
    return null;
  }
  return name;
}

PhotoStore createPhotoStore() => LocalPhotoStore();

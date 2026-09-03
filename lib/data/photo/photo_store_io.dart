import 'dart:io';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'pending_photo.dart';
import 'photo_store_api.dart';

class LocalPhotoStore implements PhotoStore {
  LocalPhotoStore({ImagePicker? picker, Uuid? uuid})
      : _picker = picker ?? ImagePicker(),
        _uuid = uuid ?? const Uuid();

  final ImagePicker _picker;
  final Uuid _uuid;

  Future<Directory> _directory() async {
    final Directory root = await getApplicationDocumentsDirectory();
    final Directory photos = Directory(p.join(root.path, 'photos'));
    if (!photos.existsSync()) await photos.create(recursive: true);
    return photos;
  }

  @override
  Future<List<PendingPhoto>> pickGallery({required int maxCount}) async {
    final List<XFile> files = await _picker.pickMultiImage(limit: maxCount);
    final List<PendingPhoto> result = <PendingPhoto>[];
    for (final XFile file in files.take(maxCount)) {
      result.add(PendingPhoto(sourceName: file.name, bytes: await file.readAsBytes()));
    }
    return result;
  }

  @override
  Future<PendingPhoto?> pickCamera() async {
    final XFile? file = await _picker.pickImage(source: ImageSource.camera);
    if (file == null) return null;
    return PendingPhoto(sourceName: file.name, bytes: await file.readAsBytes());
  }

  @override
  Future<Uint8List?> readBytes(String relativePath) async {
    final File file = File(p.join((await _directory()).parent.path, relativePath));
    return file.existsSync() ? file.readAsBytes() : null;
  }

  @override
  Future<List<String>> commit(Iterable<PendingPhoto> photos) async {
    final Directory directory = await _directory();
    final List<String> paths = <String>[];
    try {
      for (final PendingPhoto photo in photos) {
        final String name = '${_uuid.v4()}.jpg';
        final File file = File(p.join(directory.path, name));
        await file.writeAsBytes(compressPhotoBytes(photo.bytes), flush: true);
        paths.add('photos/$name');
      }
      return paths;
    } catch (_) {
      await deleteMany(paths);
      rethrow;
    }
  }

  @override
  Future<void> delete(String relativePath) async {
    final File file = File(p.join((await _directory()).parent.path, relativePath));
    if (file.existsSync()) await file.delete();
  }

  @override
  Future<void> deleteMany(Iterable<String> relativePaths) async {
    for (final String path in relativePaths) {
      await delete(path);
    }
  }

  @override
  Future<void> cleanOrphans(Set<String> referencedPaths) async {
    final Directory directory = await _directory();
    if (!directory.existsSync()) return;
    await for (final FileSystemEntity entity in directory.list()) {
      if (entity is! File) continue;
      final String relative = 'photos/${p.basename(entity.path)}';
      if (!referencedPaths.contains(relative)) await entity.delete();
    }
  }
}

PhotoStore createPhotoStore() => LocalPhotoStore();

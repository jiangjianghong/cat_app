import 'dart:typed_data';

import 'pending_photo.dart';
import 'photo_store_api.dart';

class UnsupportedPhotoStore implements PhotoStore {
  const UnsupportedPhotoStore();

  UnsupportedError _unsupported() =>
      UnsupportedError('Photo storage is not available on this platform');

  @override
  Future<List<PendingPhoto>> pickGallery({required int maxCount}) async =>
      throw _unsupported();

  @override
  Future<PendingPhoto?> pickCamera() async => throw _unsupported();

  @override
  Future<Uint8List?> readBytes(String relativePath) async => throw _unsupported();

  @override
  Future<List<String>> commit(Iterable<PendingPhoto> photos) async =>
      throw _unsupported();

  @override
  Future<void> delete(String relativePath) async => throw _unsupported();

  @override
  Future<void> deleteMany(Iterable<String> relativePaths) async =>
      throw _unsupported();

  @override
  Future<void> cleanOrphans(Set<String> referencedPaths) async =>
      throw _unsupported();
}

PhotoStore createPhotoStore() => const UnsupportedPhotoStore();

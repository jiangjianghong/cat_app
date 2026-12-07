import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'pending_photo.dart';

abstract interface class PhotoStore {
  Future<List<PendingPhoto>> pickGallery({required int maxCount});

  Future<PendingPhoto?> pickCamera();

  Future<Uint8List?> readBytes(String relativePath);

  Future<List<String>> commit(Iterable<PendingPhoto> photos);

  Future<void> delete(String relativePath);

  Future<void> deleteMany(Iterable<String> relativePaths);

  Future<void> cleanOrphans(Set<String> referencedPaths);
}

class PhotoDecodeException implements Exception {
  const PhotoDecodeException();

  @override
  String toString() => '无法读取这张图片，请选择其他图片';
}

Uint8List compressPhotoBytes(Uint8List source) {
  final img.Image? raw;
  try {
    raw = img.decodeImage(source);
  } on Object {
    throw const PhotoDecodeException();
  }
  if (raw == null) throw const PhotoDecodeException();
  final img.Image decoded = img.bakeOrientation(raw);
  final int longest = decoded.width > decoded.height
      ? decoded.width
      : decoded.height;
  final img.Image resized = longest > 1600
      ? (decoded.width >= decoded.height
            ? img.copyResize(decoded, width: 1600)
            : img.copyResize(decoded, height: 1600))
      : decoded;
  return Uint8List.fromList(img.encodeJpg(resized, quality: 85));
}

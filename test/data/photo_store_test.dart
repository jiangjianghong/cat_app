import 'dart:typed_data';

import 'package:cat_app/data/photo/photo_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:uuid/uuid.dart';

void main() {
  test('invalid image bytes throw a stable decode exception', () {
    expect(
      () => compressPhotoBytes(Uint8List.fromList(<int>[1, 2, 3])),
      throwsA(isA<PhotoDecodeException>()),
    );
  });

  test('ordinary photo compression bakes EXIF orientation', () {
    final img.Image source = img.Image(width: 80, height: 40);
    source.exif.imageIfd.orientation = 6;
    final img.Image output = img.decodeJpg(
      compressPhotoBytes(Uint8List.fromList(img.encodeJpg(source))),
    )!;
    expect((output.width, output.height), (40, 80));
  });

  test('commit 压缩最长边到 1600 并返回逻辑路径', () async {
    final PhotoStore store = MemoryPhotoStore();
    final PendingPhoto source = PendingPhoto(
      sourceName: 'raw.png',
      bytes: Uint8List.fromList(
        img.encodePng(img.Image(width: 2000, height: 1000)),
      ),
    );

    final List<String> paths = await store.commit(<PendingPhoto>[source]);

    expect(paths, hasLength(1));
    expect(paths.single, matches(RegExp(r'^photos/[0-9a-f-]+\.jpg$')));
    final Uint8List bytes = (await store.readBytes(paths.single))!;
    final img.Image decoded = img.decodeJpg(bytes)!;
    expect(decoded.width, 1600);
    expect(decoded.height, 800);
  });

  test('cleanOrphans 删除未被引用的文件', () async {
    final MemoryPhotoStore store = MemoryPhotoStore();
    final List<String> paths = await store.commit(<PendingPhoto>[
      PendingPhoto(sourceName: 'a.png', bytes: _tinyJpeg()),
      PendingPhoto(sourceName: 'b.png', bytes: _tinyJpeg()),
    ]);

    await store.cleanOrphans(<String>{paths.first});

    expect(await store.readBytes(paths.first), isNotNull);
    expect(await store.readBytes(paths.last), isNull);
  });
}

Uint8List _tinyJpeg() =>
    Uint8List.fromList(img.encodeJpg(img.Image(width: 2, height: 2)));

class MemoryPhotoStore implements PhotoStore {
  final Map<String, Uint8List> files = <String, Uint8List>{};
  final Uuid _uuid = const Uuid();

  @override
  Future<List<PendingPhoto>> pickGallery({required int maxCount}) async =>
      <PendingPhoto>[];

  @override
  Future<PendingPhoto?> pickCamera() async => null;

  @override
  Future<Uint8List?> readBytes(String relativePath) async =>
      files[relativePath];

  @override
  Future<List<String>> commit(Iterable<PendingPhoto> photos) async {
    final List<String> paths = <String>[];
    for (final PendingPhoto photo in photos) {
      final String path = 'photos/${_uuid.v4()}.jpg';
      files[path] = compressPhotoBytes(photo.bytes);
      paths.add(path);
    }
    return paths;
  }

  @override
  Future<void> delete(String relativePath) async => files.remove(relativePath);

  @override
  Future<void> deleteMany(Iterable<String> relativePaths) async {
    for (final String path in relativePaths) {
      files.remove(path);
    }
  }

  @override
  Future<void> cleanOrphans(Set<String> referencedPaths) async {
    files.removeWhere(
      (String key, Uint8List _) => !referencedPaths.contains(key),
    );
  }
}

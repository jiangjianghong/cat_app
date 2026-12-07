import 'dart:typed_data';
import 'dart:ui';

import 'package:cat_app/data/photo/photo_store.dart';
import 'package:cat_app/features/cat/avatar_image_processor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('avatar output is a real 512 square JPEG', () {
    final img.Image input = img.Image(width: 900, height: 400);
    img.fillRect(
      input,
      x1: 250,
      y1: 0,
      x2: 649,
      y2: 399,
      color: img.ColorRgb8(220, 30, 40),
    );
    final AvatarSource source = prepareAvatarSource(
      PendingPhoto(
        sourceName: 'wide.png',
        bytes: Uint8List.fromList(img.encodePng(input)),
      ),
    );
    final PendingPhoto output = renderAvatarCrop(
      source: source,
      crop: const AvatarCropRect(x: 250, y: 0, size: 400),
    );
    final img.Image decoded = img.decodeJpg(output.bytes)!;
    expect((decoded.width, decoded.height), (512, 512));
    expect(decoded.getPixel(256, 256).r, greaterThan(200));
    expect(decoded.getPixel(256, 256).g, lessThan(50));
    expect(output.sourceName, 'avatar.jpg');
    final img.Image stored = img.decodeJpg(compressPhotoBytes(output.bytes))!;
    expect((stored.width, stored.height), (512, 512));
  });

  test('invalid images use a stable decoding exception', () {
    expect(
      () => decodeAvatarSource(Uint8List.fromList(<int>[1, 2, 3])),
      throwsA(isA<PhotoDecodeException>()),
    );
  });

  test('EXIF orientation is applied before crop geometry', () {
    final img.Image input = img.Image(width: 60, height: 30);
    input.exif.imageIfd.orientation = 6;
    final AvatarSource source = decodeAvatarSource(
      Uint8List.fromList(img.encodeJpg(input)),
    );
    expect((source.width, source.height), (30, 60));
  });

  test('extreme translations and zoom stay in source bounds', () {
    for (final Offset offset in <Offset>[
      const Offset(-10000, -10000),
      const Offset(-10000, 10000),
      const Offset(10000, -10000),
      const Offset(10000, 10000),
    ]) {
      for (final double scale in <double>[0.75, 4.5, 1000]) {
        final AvatarCropRect crop = sourceCropRect(
          sourceSize: const Size(900, 400),
          cropExtent: 300,
          totalScale: scale,
          imageCenterOffset: offset,
        );
        expect(crop.x, greaterThanOrEqualTo(0));
        expect(crop.y, greaterThanOrEqualTo(0));
        expect(crop.size, greaterThanOrEqualTo(1));
        expect(crop.x + crop.size, lessThanOrEqualTo(900));
        expect(crop.y + crop.size, lessThanOrEqualTo(400));
      }
    }
  });
}

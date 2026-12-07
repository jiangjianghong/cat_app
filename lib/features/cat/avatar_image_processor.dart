import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../../data/photo/photo_store.dart';

@immutable
class AvatarSource {
  const AvatarSource({required this.image});

  /// Source pixels after EXIF orientation has been applied.
  final img.Image image;
  int get width => image.width;
  int get height => image.height;
}

@immutable
class AvatarCropRect {
  const AvatarCropRect({required this.x, required this.y, required this.size});

  final int x;
  final int y;
  final int size;
}

const int maxAvatarSourceBytes = 24 * 1024 * 1024;
const int maxAvatarSourcePixels = 40000000;
const int maxAvatarWorkDimension = 2048;

AvatarSource decodeAvatarSource(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > maxAvatarSourceBytes) {
    throw const PhotoDecodeException();
  }
  try {
    final img.Image? decoded = img.decodeImage(bytes);
    if (decoded == null ||
        decoded.width < 1 ||
        decoded.height < 1 ||
        decoded.width * decoded.height > maxAvatarSourcePixels) {
      throw const PhotoDecodeException();
    }
    img.Image oriented = img.bakeOrientation(decoded);
    // Cap the in-memory working image so 12MP–50MP photos do not OOM on mobile.
    final int longest = math.max(oriented.width, oriented.height);
    if (longest > maxAvatarWorkDimension) {
      oriented = img.copyResize(
        oriented,
        width: oriented.width >= oriented.height
            ? maxAvatarWorkDimension
            : null,
        height: oriented.height > oriented.width
            ? maxAvatarWorkDimension
            : null,
      );
    }
    return AvatarSource(image: oriented);
  } on PhotoDecodeException {
    rethrow;
  } on Object {
    throw const PhotoDecodeException();
  }
}

AvatarSource prepareAvatarSource(PendingPhoto source) =>
    decodeAvatarSource(source.bytes);

class PreparedAvatarPreview {
  const PreparedAvatarPreview({
    required this.source,
    required this.previewBytes,
  });

  final AvatarSource source;
  final Uint8List previewBytes;
}

PreparedAvatarPreview prepareAvatarPreviewSync(Uint8List bytes) {
  final AvatarSource source = decodeAvatarSource(bytes);
  final img.Image preview = math.max(source.width, source.height) > 1600
      ? img.copyResize(
          source.image,
          width: source.width >= source.height ? 1600 : null,
          height: source.height > source.width ? 1600 : null,
        )
      : source.image;
  return PreparedAvatarPreview(
    source: source,
    previewBytes: Uint8List.fromList(img.encodeJpg(preview, quality: 85)),
  );
}

Future<PreparedAvatarPreview> prepareAvatarPreviewAsync(Uint8List bytes) =>
    compute<Uint8List, PreparedAvatarPreview>(prepareAvatarPreviewSync, bytes);

Uint8List _cropAvatarIsolate(({AvatarSource source, AvatarCropRect crop}) args) =>
    cropAvatarJpeg(source: args.source, crop: args.crop);

Future<PendingPhoto> renderAvatarCropAsync({
  required AvatarSource source,
  required AvatarCropRect crop,
}) async => PendingPhoto(
  sourceName: 'avatar.jpg',
  bytes: await compute<({AvatarSource source, AvatarCropRect crop}), Uint8List>(
    _cropAvatarIsolate,
    (source: source, crop: crop),
  ),
);

/// Convert the visible square into oriented source pixel coordinates.
/// [imageCenterOffset] is measured from the viewport center, in screen pixels.
AvatarCropRect sourceCropRect({
  required Size sourceSize,
  required double cropExtent,
  required double totalScale,
  required Offset imageCenterOffset,
}) {
  if (!sourceSize.width.isFinite ||
      !sourceSize.height.isFinite ||
      sourceSize.width < 1 ||
      sourceSize.height < 1 ||
      !cropExtent.isFinite ||
      cropExtent <= 0 ||
      !totalScale.isFinite ||
      totalScale <= 0 ||
      !imageCenterOffset.dx.isFinite ||
      !imageCenterOffset.dy.isFinite) {
    throw ArgumentError('裁剪尺寸和缩放必须为有效正数');
  }
  final int width = sourceSize.width.floor();
  final int height = sourceSize.height.floor();
  final int size = (cropExtent / totalScale).floor().clamp(
    1,
    math.min(width, height),
  );
  final double centerX = width / 2 - imageCenterOffset.dx / totalScale;
  final double centerY = height / 2 - imageCenterOffset.dy / totalScale;
  return AvatarCropRect(
    x: (centerX - size / 2).round().clamp(0, width - size),
    y: (centerY - size / 2).round().clamp(0, height - size),
    size: size,
  );
}

Uint8List cropAvatarJpeg({
  required AvatarSource source,
  required AvatarCropRect crop,
}) {
  final int size = crop.size.clamp(1, math.min(source.width, source.height));
  final img.Image cropped = img.copyCrop(
    source.image,
    x: crop.x.clamp(0, source.width - size),
    y: crop.y.clamp(0, source.height - size),
    width: size,
    height: size,
  );
  final img.Image resized = img.copyResize(
    cropped,
    width: 512,
    height: 512,
    interpolation: img.Interpolation.cubic,
  );
  return Uint8List.fromList(img.encodeJpg(resized, quality: 90));
}

PendingPhoto renderAvatarCrop({
  required AvatarSource source,
  required AvatarCropRect crop,
}) => PendingPhoto(
  sourceName: 'avatar.jpg',
  bytes: cropAvatarJpeg(source: source, crop: crop),
);

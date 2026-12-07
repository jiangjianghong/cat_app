import 'dart:io';

import 'package:image/image.dart' as img;

/// 从 1024x1024 原图生成全平台（Android / iOS / macOS / Web / Windows）应用图标。
///
/// 用法：
/// `dart run tool/generate_app_icons.dart [原图路径]`
/// 若省略参数，默认读取 `assets/icon/app_icon.png`。
Future<void> main(List<String> args) async {
  final String inputPath = args.isNotEmpty ? args.first : 'assets/icon/app_icon.png';
  final File inputFile = File(inputPath);
  if (!inputFile.existsSync()) {
    stderr.writeln('找不到源图标文件：$inputPath');
    exitCode = 1;
    return;
  }

  final img.Image? decoded = img.decodeImage(await inputFile.readAsBytes());
  if (decoded == null) {
    stderr.writeln('无法解码图片：$inputPath');
    exitCode = 1;
    return;
  }

  final img.Image baked = img.bakeOrientation(decoded);
  final img.Image square = _centerCropSquare(baked);
  final img.Image master = _toOpaqueRgb(
    square.width == 1024 && square.height == 1024
        ? square
        : img.copyResize(
            square,
            width: 1024,
            height: 1024,
            interpolation: img.Interpolation.cubic,
          ),
  );

  // 1. 保存标准化 1024x1024 无透明通道 PNG 源文件
  _writePng('assets/icon/app_icon.png', master);

  // 2. Android 传统 mipmap + 自适应前景图（API 26+）
  const Map<String, int> androidLegacy = <String, int>{
    'mdpi': 48,
    'hdpi': 72,
    'xhdpi': 96,
    'xxhdpi': 144,
    'xxxhdpi': 192,
  };
  for (final MapEntry<String, int> entry in androidLegacy.entries) {
    _writePng(
      'android/app/src/main/res/mipmap-${entry.key}/ic_launcher.png',
      _resizeOpaque(master, entry.value),
    );
  }

  const Map<String, int> androidAdaptive = <String, int>{
    'mdpi': 108,
    'hdpi': 162,
    'xhdpi': 216,
    'xxhdpi': 324,
    'xxxhdpi': 432,
  };
  for (final MapEntry<String, int> entry in androidAdaptive.entries) {
    _writePng(
      'android/app/src/main/res/mipmap-${entry.key}/ic_launcher_foreground.png',
      _resizeOpaque(master, entry.value),
    );
  }

  // 3. iOS AppIcon.appiconset（全部 24-bit 不透明 RGB PNG，满足 App Store 规范）
  const Map<String, int> iosIcons = <String, int>{
    'Icon-App-20x20@1x.png': 20,
    'Icon-App-20x20@2x.png': 40,
    'Icon-App-20x20@3x.png': 60,
    'Icon-App-29x29@1x.png': 29,
    'Icon-App-29x29@2x.png': 58,
    'Icon-App-29x29@3x.png': 87,
    'Icon-App-40x40@1x.png': 40,
    'Icon-App-40x40@2x.png': 80,
    'Icon-App-40x40@3x.png': 120,
    'Icon-App-60x60@2x.png': 120,
    'Icon-App-60x60@3x.png': 180,
    'Icon-App-76x76@1x.png': 76,
    'Icon-App-76x76@2x.png': 152,
    'Icon-App-83.5x83.5@2x.png': 167,
    'Icon-App-1024x1024@1x.png': 1024,
  };
  for (final MapEntry<String, int> entry in iosIcons.entries) {
    _writePng(
      'ios/Runner/Assets.xcassets/AppIcon.appiconset/${entry.key}',
      _resizeOpaque(master, entry.value),
    );
  }

  // 4. macOS AppIcon.appiconset
  const List<int> macosSizes = <int>[16, 32, 64, 128, 256, 512, 1024];
  for (final int size in macosSizes) {
    _writePng(
      'macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$size.png',
      _resizeOpaque(master, size),
    );
  }

  // 5. Web favicon & PWA icons
  _writePng('web/favicon.png', _resizeOpaque(master, 48));
  _writePng('web/icons/Icon-192.png', _resizeOpaque(master, 192));
  _writePng('web/icons/Icon-512.png', _resizeOpaque(master, 512));
  _writePng('web/icons/Icon-maskable-192.png', _resizeOpaque(master, 192));
  _writePng('web/icons/Icon-maskable-512.png', _resizeOpaque(master, 512));

  // 6. Windows 多分辨率 app_icon.ico
  const List<int> windowsSizes = <int>[16, 24, 32, 48, 64, 128, 256];
  final List<img.Image> icoFrames = <img.Image>[
    for (final int size in windowsSizes) _resizeOpaque(master, size),
  ];
  final File icoFile = File('windows/runner/resources/app_icon.ico');
  icoFile.parent.createSync(recursive: true);
  icoFile.writeAsBytesSync(img.IcoEncoder().encodeImages(icoFrames));

  stdout.writeln('全平台应用图标生成完成！');
}

img.Image _centerCropSquare(img.Image source) {
  if (source.width == source.height) return source;
  final int side = source.width < source.height ? source.width : source.height;
  final int x = (source.width - side) ~/ 2;
  final int y = (source.height - side) ~/ 2;
  return img.copyCrop(source, x: x, y: y, width: side, height: side);
}

img.Image _toOpaqueRgb(img.Image source) {
  final img.Image rgb = img.Image(
    width: source.width,
    height: source.height,
    numChannels: 3,
  );
  img.fill(rgb, color: img.ColorRgb8(250, 246, 240));
  img.compositeImage(rgb, source);
  return rgb;
}

img.Image _resizeOpaque(img.Image master, int size) {
  if (master.width == size && master.height == size) return master;
  return _toOpaqueRgb(
    img.copyResize(
      master,
      width: size,
      height: size,
      interpolation: img.Interpolation.average,
    ),
  );
}

void _writePng(String path, img.Image image) {
  final File file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(img.encodePng(image));
}

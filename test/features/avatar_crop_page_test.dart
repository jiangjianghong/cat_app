import 'dart:typed_data';

import 'package:cat_app/data/photo/photo_store.dart';
import 'package:cat_app/features/cat/avatar_crop_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  late PendingPhoto photo;
  setUp(() {
    photo = PendingPhoto(
      sourceName: 'wide.png',
      bytes: Uint8List.fromList(
        img.encodePng(img.Image(width: 900, height: 400)),
      ),
    );
  });

  Future<void> openCrop(
    WidgetTester tester,
    ValueChanged<PendingPhoto?> result,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result(
                  await Navigator.of(context).push<PendingPhoto>(
                    MaterialPageRoute<PendingPhoto>(
                      builder: (_) => AvatarCropPage(photo: photo),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  testWidgets('cancel returns no replacement image', (
    WidgetTester tester,
  ) async {
    bool completed = false;
    PendingPhoto? result;
    await openCrop(tester, (PendingPhoto? value) {
      completed = true;
      result = value;
    });
    await tester.tap(find.byTooltip('取消裁剪'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(completed, isTrue);
    expect(result, isNull);
  });

  testWidgets('drag clamps at edges and wheel zoom stops at six', (
    WidgetTester tester,
  ) async {
    await openCrop(tester, (_) {});
    await tester.drag(
      find.byType(AvatarCropViewport),
      const Offset(2000, 2000),
    );
    await tester.pump();
    AvatarCropViewport viewport = tester.widget(
      find.byType(AvatarCropViewport),
    );
    expect(viewport.offset.dy, 0);
    expect(
      viewport.offset.dx.abs(),
      lessThanOrEqualTo(
        (viewport.source.width * viewport.totalScale - viewport.extent) / 2,
      ),
    );
    final Offset center = tester.getCenter(find.byType(AvatarCropViewport));
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: center,
        scrollDelta: const Offset(0, -100000),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pump();
    viewport = tester.widget(find.byType(AvatarCropViewport));
    expect(viewport.zoom, 6);
    await tester.drag(
      find.byType(AvatarCropViewport),
      const Offset(-10000, 10000),
    );
    await tester.pump();
    viewport = tester.widget(find.byType(AvatarCropViewport));
    expect(
      viewport.offset.dx.abs(),
      lessThanOrEqualTo(
        (viewport.source.width * viewport.totalScale - viewport.extent) / 2,
      ),
    );
    expect(
      viewport.offset.dy.abs(),
      lessThanOrEqualTo(
        (viewport.source.height * viewport.totalScale - viewport.extent) / 2,
      ),
    );
  });

  testWidgets('confirmation returns 512 square JPEG bytes', (
    WidgetTester tester,
  ) async {
    PendingPhoto? result;
    await openCrop(tester, (PendingPhoto? value) => result = value);
    await tester.tap(find.text('使用头像'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(result, isNotNull);
    final img.Image output = img.decodeJpg(result!.bytes)!;
    expect((output.width, output.height), (512, 512));
  });
}

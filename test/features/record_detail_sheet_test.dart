import 'dart:async';

import 'package:cat_app/core/theme/app_theme.dart';
import 'package:cat_app/core/theme/colors.dart';
import 'package:cat_app/data/models/record_presentation.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/features/cat/widgets/stored_photo.dart';
import 'package:cat_app/features/detail/record_detail_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

const _body = '今天在窗边晒太阳，吃完饭后又睡了一个舒服的午觉。';
const _paths = <String>[
  'photos/first.png',
  'photos/second.png',
  'photos/third.png',
];
final Uint8List _imageBytes = Uint8List.fromList(
  img.encodePng(img.Image(width: 8, height: 8)),
);

RecordPresentation _record({
  String body = _body,
  String? primarySummary,
  Map<String, String>? details,
  List<String> photoPaths = const <String>[],
  String? note,
}) => RecordPresentation(
  recordId: 'diary-record',
  catId: 'cat',
  type: RecordType.diary,
  occurredAt: DateTime(2026, 11, 27, 12, 30),
  primarySummary: primarySummary ?? body,
  details: details ?? <String, String>{'心情': '开心', '正文': body},
  photoPaths: photoPaths,
  note: note,
);

Finder _selectableText(String text) => find.byWidgetPredicate(
  (Widget widget) => widget is SelectableText && widget.data == text,
);

Finder _photoButton(String tooltip) => find.byWidgetPredicate(
  (Widget widget) => widget is IconButton && widget.tooltip == tooltip,
);

Future<void> _finishTransition(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

Future<void> _openSheet(
  WidgetTester tester,
  RecordPresentation record, {
  Set<String> missingPaths = const <String>{},
  double textScale = 1,
  bool reduceMotion = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        storedPhotoBytesProvider.overrideWith(
          (Ref ref, String path) async =>
              missingPaths.contains(path) ? null : _imageBytes,
        ),
      ],
      child: MaterialApp(
        theme: buildAppTheme(
          brightness: Brightness.light,
          accent: catThemePalette.first,
        ),
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: reduceMotion,
          ),
          child: child!,
        ),
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () {
                  unawaited(showRecordDetailSheet(context, record: record));
                },
                child: const Text('打开详情'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
  await tester.tap(find.text('打开详情'));
  await _finishTransition(tester);
}

Future<void> _openPhoto(WidgetTester tester, int index) async {
  final Finder thumbnail = find.byType(StoredPhoto).at(index);
  await tester.ensureVisible(thumbnail);
  await tester.tap(thumbnail);
  await _finishTransition(tester);
}

void _expectPage(WidgetTester tester, int index) {
  expect(find.text('${index + 1} / ${_paths.length}'), findsOneWidget);
  expect(
    tester.widget<PageView>(find.byType(PageView)).controller!.page,
    closeTo(index.toDouble(), .001),
  );
  expect(
    tester.widget<IconButton>(_photoButton('上一张照片')).onPressed,
    index == 0 ? isNull : isNotNull,
  );
  expect(
    tester.widget<IconButton>(_photoButton('下一张照片')).onPressed,
    index == _paths.length - 1 ? isNull : isNotNull,
  );
}

void main() {
  testWidgets('日记摘要与正文相同时只渲染一份可选正文', (WidgetTester tester) async {
    await _openSheet(tester, _record(note: '晚饭后再观察精神状态'));

    expect(_selectableText(_body), findsOneWidget);
    expect(find.text('正文'), findsOneWidget);
    expect(_selectableText('开心'), findsOneWidget);
    expect(_selectableText('晚饭后再观察精神状态'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('未出现在详细字段中的摘要仍保留展示', (WidgetTester tester) async {
    await _openSheet(
      tester,
      _record(primarySummary: '今天的独立摘要', details: const {'心情': '开心'}),
    );

    expect(_selectableText('今天的独立摘要'), findsOneWidget);
    expect(_selectableText('开心'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('三张照片的前后按钮逐张翻页并在两端禁用', (WidgetTester tester) async {
    await _openSheet(tester, _record(photoPaths: _paths));
    await _openPhoto(tester, 0);
    _expectPage(tester, 0);

    await tester.tap(_photoButton('上一张照片'));
    await _finishTransition(tester);
    _expectPage(tester, 0);

    for (final int index in <int>[1, 2]) {
      await tester.tap(_photoButton('下一张照片'));
      await _finishTransition(tester);
      _expectPage(tester, index);
    }
    await tester.tap(_photoButton('下一张照片'));
    await _finishTransition(tester);
    _expectPage(tester, 2);

    for (final int index in <int>[1, 0]) {
      await tester.tap(_photoButton('上一张照片'));
      await _finishTransition(tester);
      _expectPage(tester, index);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('从所点缩略图打开后支持左右方向键且不会越过边界', (WidgetTester tester) async {
    await _openSheet(tester, _record(photoPaths: _paths));
    await _openPhoto(tester, 1);
    _expectPage(tester, 1);

    for (final int index in <int>[0, 0]) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await _finishTransition(tester);
      _expectPage(tester, index);
    }
    for (final int index in <int>[1, 2, 2]) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _finishTransition(tester);
      _expectPage(tester, index);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('缺失图片显示占位仍可按钮和键盘翻页并返回详情', (WidgetTester tester) async {
    await _openSheet(
      tester,
      _record(photoPaths: _paths),
      missingPaths: <String>{_paths[1]},
    );
    await _openPhoto(tester, 1);
    _expectPage(tester, 1);
    expect(
      find.byIcon(Icons.broken_image_outlined).hitTestable(),
      findsOneWidget,
    );

    await tester.tap(_photoButton('下一张照片'));
    await _finishTransition(tester);
    _expectPage(tester, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await _finishTransition(tester);
    _expectPage(tester, 1);
    expect(
      find.byIcon(Icons.broken_image_outlined).hitTestable(),
      findsOneWidget,
    );
    await tester.tap(_photoButton('上一张照片'));
    await _finishTransition(tester);
    _expectPage(tester, 0);

    await tester.pageBack();
    await _finishTransition(tester);
    expect(_selectableText(_body), findsOneWidget);
    expect(find.byType(PageView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320宽和两倍字体下详情可滚动且减少动态效果时查看器仍可操作', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final String longBody = List<String>.filled(6, _body).join('\n');
    await _openSheet(
      tester,
      _record(
        body: longBody,
        note: '记得补充新鲜饮水，并在下次记录时观察食欲和精神状态。',
        photoPaths: _paths,
      ),
      textScale: 2,
      reduceMotion: true,
    );
    expect(_selectableText(longBody), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _openPhoto(tester, 2);
    _expectPage(tester, 2);

    for (final String tooltip in <String>['上一张照片', '下一张照片']) {
      final Finder button = _photoButton(tooltip);
      final Rect bounds = tester.getRect(button);
      expect(bounds.width, greaterThanOrEqualTo(44));
      expect(bounds.height, greaterThanOrEqualTo(44));
      expect(bounds.left, greaterThanOrEqualTo(0));
      expect(bounds.right, lessThanOrEqualTo(320));
      expect(bounds.top, greaterThanOrEqualTo(0));
      expect(bounds.bottom, lessThanOrEqualTo(900));
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await _finishTransition(tester);
    _expectPage(tester, 1);
    await tester.tap(_photoButton('上一张照片'));
    await _finishTransition(tester);
    _expectPage(tester, 0);
    expect(tester.takeException(), isNull);
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cat_app/core/theme/app_theme.dart';
import 'package:cat_app/core/theme/colors.dart';
import 'package:cat_app/core/widgets/paw_particles.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/record_draft.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/photo/photo_store.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/features/record/record_sheet.dart';
import 'package:cat_app/features/record/record_sheet_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _body = '今天在窗边看小鸟，午饭吃得很好。';
const _note = '晚饭后再观察一次';

Finder _field(String hint) => find.byWidgetPredicate(
  (Widget widget) => widget is TextField && widget.decoration?.hintText == hint,
);

Finder _choice(String label) => find.widgetWithText(ChoiceChip, label);

final class _FormObserver extends ProviderObserver {
  final Set<Object> activeForms = <Object>{};

  @override
  void didAddProvider(ProviderObserverContext context, Object? value) {
    if (value is RecordDraft) activeForms.add(context.provider);
  }

  @override
  void didDisposeProvider(ProviderObserverContext context) {
    activeForms.remove(context.provider);
  }
}

class _SheetRecords implements RecordRepository {
  final List<CatRecord> attempts = <CatRecord>[];
  final List<CatRecord> saved = <CatRecord>[];
  Completer<void>? gate;
  bool failNext = false;

  @override
  Future<CatRecord> add({
    required String catId,
    required RecordType type,
    required DateTime occurredAt,
    double? numValue,
    String? textValue,
    Map<String, Object?>? extra,
    List<String>? photoPaths,
  }) async {
    final CatRecord row = CatRecord(
      id: 'record-${attempts.length + 1}',
      catId: catId,
      type: type.storageKey,
      occurredAt: occurredAt.millisecondsSinceEpoch,
      numValue: numValue,
      textValue: textValue,
      extraJson: extra == null ? null : jsonEncode(extra),
      photoPaths: photoPaths == null ? null : jsonEncode(photoPaths),
      createdAt: DateTime.now().millisecondsSinceEpoch,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    attempts.add(row);
    await gate?.future;
    if (failNext) {
      failNext = false;
      throw StateError('storage failed');
    }
    saved.add(row);
    return row;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SheetPhotos implements PhotoStore {
  Completer<List<PendingPhoto>>? gallery;

  @override
  Future<List<PendingPhoto>> pickGallery({required int maxCount}) async =>
      await gallery?.future ?? <PendingPhoto>[];

  @override
  Future<PendingPhoto?> pickCamera() async => null;

  @override
  Future<Uint8List?> readBytes(String relativePath) async => null;

  @override
  Future<List<String>> commit(Iterable<PendingPhoto> photos) async =>
      <String>[];

  @override
  Future<void> delete(String relativePath) async {}

  @override
  Future<void> deleteMany(Iterable<String> relativePaths) async {}

  @override
  Future<void> cleanOrphans(Set<String> referencedPaths) async {}
}

void main() {
  late _SheetRecords records;
  late _SheetPhotos photos;
  late _FormObserver observer;
  late ProviderContainer container;
  late ValueNotifier<double> textScale;

  setUp(() {
    records = _SheetRecords();
    photos = _SheetPhotos();
    observer = _FormObserver();
    textScale = ValueNotifier<double>(1);
    container = ProviderContainer(
      observers: <ProviderObserver>[observer],
      overrides: [
        recordRepositoryProvider.overrideWithValue(records),
        photoStoreProvider.overrideWithValue(photos),
      ],
    );
  });

  tearDown(() {
    container.dispose();
    textScale.dispose();
  });

  Future<void> finishRoute(WidgetTester tester) async {
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> mount(
    WidgetTester tester, {
    RecordType type = RecordType.diary,
    bool reduceMotion = false,
    Rect? sourceRect,
    bool settleEntrance = true,
    GlobalKey<NavigatorState>? navigatorKey,
    bool dedicatedSourcePage = false,
  }) async {
    Widget sourcePage(BuildContext context) => Scaffold(
      body: Center(
        child: FilledButton(
          onPressed: () => unawaited(
            showRecordSheet(
              context,
              catId: 'cat-id',
              type: type,
              sourceRect: sourceRect,
            ),
          ),
          child: const Text('新增记录'),
        ),
      ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: navigatorKey,
          theme: buildAppTheme(
            brightness: Brightness.light,
            accent: catThemePalette.first,
          ),
          builder: (BuildContext context, Widget? child) =>
              ValueListenableBuilder<double>(
                valueListenable: textScale,
                builder: (BuildContext context, double scale, Widget? child) =>
                    MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        textScaler: TextScaler.linear(scale),
                        disableAnimations: reduceMotion,
                      ),
                      child: child!,
                    ),
                child: child,
              ),
          home: Builder(
            builder: (BuildContext context) => dedicatedSourcePage
                ? Scaffold(
                    body: Center(
                      child: FilledButton(
                        onPressed: () => unawaited(
                          Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(builder: sourcePage),
                          ),
                        ),
                        child: const Text('打开来源页'),
                      ),
                    ),
                  )
                : sourcePage(context),
          ),
        ),
      ),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
    if (dedicatedSourcePage) {
      await tester.tap(find.text('打开来源页'));
      await finishRoute(tester);
    }
    await tester.tap(find.text('新增记录'));
    if (settleEntrance) {
      await finishRoute(tester);
    } else {
      await tester.pump();
    }
  }

  Future<void> tapVisible(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pump();
  }

  Future<void> fillDiary(WidgetTester tester) async {
    await tester.enterText(_field('写下今天的故事'), _body);
    await tester.pump();
    await tapVisible(tester, _choice('开心'));
    await tapVisible(tester, _choice('昨天'));
    await tapVisible(tester, find.text('添加备注'));
    await tester.enterText(_field('写点备注'), _note);
    await tester.pump();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
  }

  Future<void> save(WidgetTester tester) async {
    await tapVisible(tester, find.widgetWithText(FilledButton, '保存'));
    await tester.pump();
  }

  Future<void> closeSheet(WidgetTester tester) async {
    Navigator.of(tester.element(find.byType(RecordSheet))).pop();
    await finishRoute(tester);
  }

  testWidgets('日记实际填写并重建后保存正文心情备注和所选日期', (tester) async {
    await mount(tester);
    final DateTime openedAt = tester
        .widget<RecordSheet>(find.byType(RecordSheet))
        .initialNow;
    await fillDiary(tester);
    textScale.value = 1.1;
    await tester.pump();
    await tapVisible(tester, find.text('添加照片'));
    expect(find.text(_body), findsOneWidget);
    expect(find.text(_note), findsOneWidget);
    expect(tester.widget<ChoiceChip>(_choice('开心')).selected, isTrue);
    expect(tester.widget<ChoiceChip>(_choice('昨天')).selected, isTrue);
    expect(observer.activeForms, hasLength(1));

    await save(tester);
    expect(records.saved, hasLength(1));
    final CatRecord row = records.saved.single;
    expect(row.catId, 'cat-id');
    expect(row.type, 'diary');
    expect(row.textValue, _body);
    expect(jsonDecode(row.extraJson!), <String, Object?>{
      'mood': 'happy',
      'note': _note,
    });
    expect(
      row.occurredAt,
      DateTime(
        openedAt.year,
        openedAt.month,
        openedAt.day - 1,
        openedAt.hour,
        openedAt.minute,
      ).millisecondsSinceEpoch,
    );
    await tester.pump(const Duration(milliseconds: 500));
    await finishRoute(tester);
    expect(find.byType(RecordSheet), findsNothing);
    expect(observer.activeForms, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('体重表单真实保存路径写入数值且减弱动画直接结束', (tester) async {
    await mount(tester, type: RecordType.weight, reduceMotion: true);
    final RenderRecordSheetMorph morph = tester.renderObject(
      find.byType(RecordSheetMorph),
    );
    expect(morph.visualRect, morph.targetRect);
    expect(morph.topRadius, 32);
    for (final AnimatedSize animation in tester.widgetList<AnimatedSize>(
      find.descendant(
        of: find.byType(RecordSheet),
        matching: find.byType(AnimatedSize),
      ),
    )) {
      expect(animation.duration, Duration.zero);
    }
    await save(tester);
    expect(records.saved, hasLength(1));
    expect(records.saved.single.type, 'weight');
    expect(records.saved.single.numValue, 4.0);
    expect(find.byType(PawParticles), findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.byType(RecordSheet), findsNothing);
    await finishRoute(tester);
    expect(observer.activeForms, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('记录弹窗从屏幕底部优雅滑入，取消时沿底部滑出（不从按钮形变）', (tester) async {
    const Rect source = Rect.fromLTWH(24, 80, 160, 140);
    await mount(
      tester,
      type: RecordType.bath,
      sourceRect: source,
      settleEntrance: false,
    );
    final RenderRecordSheetMorph morph = tester.renderObject(
      find.byType(RecordSheetMorph),
    );
    expect(morph.visualRect.width, morph.targetRect.width);
    expect(morph.visualRect.top, greaterThanOrEqualTo(morph.size.height));
    expect(morph.topRadius, 32);
    await tester.pump(const Duration(milliseconds: 180));
    expect(morph.visualRect.width, morph.targetRect.width);
    expect(morph.visualRect.top, greaterThan(morph.targetRect.top));
    expect(morph.visualRect.top, lessThan(morph.size.height));
    expect(morph.topRadius, 32);
    await tester.pump(const Duration(milliseconds: 300));
    expect(morph.visualRect, morph.targetRect);
    expect(morph.topRadius, 32);

    Navigator.of(tester.element(find.byType(RecordSheet))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(morph.visualRect.width, morph.targetRect.width);
    expect(morph.visualRect.top, greaterThan(morph.targetRect.top));
    await finishRoute(tester);
    expect(find.byType(RecordSheet), findsNothing);
    expect(records.attempts, isEmpty);
    expect(find.byType(PawParticles), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('自定义日期弹性推开下方表单，关闭后恢复原高度', (tester) async {
    await mount(tester, type: RecordType.bath);
    final RenderRecordSheetMorph morph = tester.renderObject(
      find.byType(RecordSheetMorph),
    );
    final double originalHeight = morph.targetRect.height;
    await tapVisible(tester, _choice('自定义'));
    await tester.pump(const Duration(milliseconds: 120));
    final double intermediateHeight = morph.targetRect.height;
    expect(intermediateHeight, greaterThan(originalHeight));
    await tester.pump(const Duration(milliseconds: 700));
    expect(morph.targetRect.height, greaterThan(intermediateHeight));
    expect(find.bySemanticsLabel('年份'), findsOneWidget);
    expect(find.bySemanticsLabel('月份'), findsOneWidget);
    expect(find.bySemanticsLabel('日期'), findsOneWidget);
    await tapVisible(tester, _choice('自定义'));
    await tester.pump(const Duration(milliseconds: 700));
    expect(morph.targetRect.height, closeTo(originalHeight, 0.1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('保存先收圆画勾，再从底部平滑滑出，最后播放一次运动爪印', (tester) async {
    await mount(
      tester,
      type: RecordType.bath,
      sourceRect: const Rect.fromLTWH(24, 80, 160, 140),
    );
    final Finder shape = find.byKey(
      const ValueKey<String>('record-save-shape'),
    );
    final double originalWidth = tester.getSize(shape).width;
    await save(tester);
    await tester.pump(const Duration(milliseconds: 64));
    expect(tester.getSize(shape).width, lessThan(originalWidth));
    expect(tester.getSize(shape).width, greaterThan(56));
    expect(find.byType(PawParticles), findsNothing);
    await tester.pump(const Duration(milliseconds: 96));
    await tester.pump();
    expect(tester.getSize(shape), const Size(56, 56));
    // Flutter's interpolation simulation reports completion only when elapsed
    // time is strictly greater than its duration; render the next real frame.
    await tester.pump(const Duration(milliseconds: 16));
    final RenderRecordSheetMorph morph = tester.renderObject(
      find.byType(RecordSheetMorph),
    );
    final ModalRoute<dynamic> route = ModalRoute.of(
      tester.element(find.byType(RecordSheet)),
    )!;
    await tester.pump();
    expect(route.isCurrent, isFalse, reason: '对勾完成后应已开始退出路由');
    await tester.pump(const Duration(milliseconds: 120));
    expect(morph.visualRect.width, morph.targetRect.width);
    expect(morph.visualRect.top, greaterThan(morph.targetRect.top));
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pump();
    expect(find.byType(RecordSheet), findsNothing);
    expect(find.byType(PawParticles), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();
    expect(find.byType(PawParticles), findsNothing);
    expect(records.saved, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('减弱动画打开自定义日期立即落位，保存无需反馈等待', (tester) async {
    await mount(tester, type: RecordType.bath, reduceMotion: true);
    final RenderRecordSheetMorph morph = tester.renderObject(
      find.byType(RecordSheetMorph),
    );
    final double before = morph.targetRect.height;
    await tapVisible(tester, _choice('自定义'));
    await tester.pump();
    expect(morph.targetRect.height, greaterThan(before));
    expect(morph.visualRect, morph.targetRect);
    await save(tester);
    await tester.pump();
    expect(records.saved, hasLength(1));
    expect(find.byType(RecordSheet), findsNothing);
    expect(find.byType(PawParticles), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('保存退出期间来源页被移除不会向底层页面插入爪印', (tester) async {
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    await mount(
      tester,
      type: RecordType.bath,
      dedicatedSourcePage: true,
      navigatorKey: navigatorKey,
    );
    final ModalRoute<dynamic> sourceRoute = ModalRoute.of(
      tester.element(find.text('新增记录', skipOffstage: false)),
    )!;
    final ModalRoute<dynamic> sheetRoute = ModalRoute.of(
      tester.element(find.byType(RecordSheet)),
    )!;
    await save(tester);
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump();
    expect(sheetRoute.isCurrent, isFalse);
    navigatorKey.currentState!.removeRoute(sourceRoute);
    await finishRoute(tester);
    expect(records.saved, hasLength(1));
    expect(find.text('打开来源页'), findsOneWidget);
    expect(find.byType(RecordSheet), findsNothing);
    expect(find.byType(PawParticles), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('爪印播放期间离开来源页会立即清理overlay', (tester) async {
    final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
    await mount(
      tester,
      type: RecordType.bath,
      dedicatedSourcePage: true,
      navigatorKey: navigatorKey,
    );
    await save(tester);
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    await tester.pump();
    expect(find.byType(PawParticles), findsOneWidget);
    unawaited(
      navigatorKey.currentState!.push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext context) => const Scaffold(body: Text('其他页面')),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump();
    expect(find.byType(PawParticles), findsNothing);
    await finishRoute(tester);
    expect(find.text('其他页面'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('重复点击保存和成功提示期间点击都只写入一次', (tester) async {
    records.gate = Completer<void>();
    await mount(tester);
    await fillDiary(tester);
    final Finder button = find.widgetWithText(FilledButton, '保存');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.tap(button);
    await tester.pump();
    expect(records.attempts, hasLength(1));
    expect(find.text('保存中'), findsOneWidget);
    records.gate!.complete();
    await tester.pump();
    await tester.pump();
    final Finder savedButton = find.widgetWithText(FilledButton, '已保存');
    expect(tester.widget<FilledButton>(savedButton).onPressed, isNull);
    await tester.tap(savedButton);
    await tester.pump();
    expect(records.saved, hasLength(1));
    await tester.pump(const Duration(milliseconds: 500));
    await finishRoute(tester);
    expect(find.text('新增记录'), findsOneWidget);
    expect(find.byType(RecordSheet), findsNothing);
    expect(records.attempts, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('关闭后重新打开同一猫同类型表单得到全新草稿', (tester) async {
    await mount(tester);
    await fillDiary(tester);
    await closeSheet(tester);
    expect(observer.activeForms, isEmpty);
    await tester.tap(find.text('新增记录'));
    await finishRoute(tester);
    expect(find.text(_body), findsNothing);
    expect(_field('写点备注'), findsNothing);
    expect(find.text('添加备注'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(_choice('开心')).selected, isFalse);
    expect(tester.widget<ChoiceChip>(_choice('今天')).selected, isTrue);
    expect(observer.activeForms, hasLength(1));
    await save(tester);
    expect(records.attempts, isEmpty);
    expect(find.text('请填写心情、正文或添加照片'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('保存失败保留完整草稿且可重试', (tester) async {
    records.failNext = true;
    await mount(tester);
    await fillDiary(tester);
    await save(tester);
    await tester.pump();
    expect(records.saved, isEmpty);
    expect(find.text('保存失败，请重试'), findsOneWidget);
    expect(find.text(_body), findsOneWidget);
    expect(find.text(_note), findsOneWidget);
    expect(tester.widget<ChoiceChip>(_choice('开心')).selected, isTrue);
    expect(tester.widget<ChoiceChip>(_choice('昨天')).selected, isTrue);
    await save(tester);
    expect(records.saved, hasLength(1));
    expect(records.saved.single.textValue, _body);
    expect(jsonDecode(records.saved.single.extraJson!), <String, Object?>{
      'mood': 'happy',
      'note': _note,
    });
    expect(records.attempts, hasLength(2));
    await tester.pump(const Duration(milliseconds: 500));
    await finishRoute(tester);
    expect(find.byType(RecordSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final bool fail in <bool>[false, true]) {
    testWidgets('提交期间关闭表单后${fail ? '失败' : '成功'}均不访问已释放状态', (tester) async {
      records.gate = Completer<void>();
      await mount(tester);
      await fillDiary(tester);
      await save(tester);
      expect(records.attempts, hasLength(1));
      await closeSheet(tester);
      expect(observer.activeForms, isEmpty);
      if (fail) {
        records.gate!.completeError(StateError('storage failed'));
      } else {
        records.gate!.complete();
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('新增记录'), findsOneWidget);
      expect(records.saved, hasLength(fail ? 0 : 1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('退出动画期间保存完成不会再次关闭底层页面', (tester) async {
    records.gate = Completer<void>();
    await mount(tester, reduceMotion: true);
    await fillDiary(tester);
    await save(tester);
    final BuildContext sheetContext = tester.element(find.byType(RecordSheet));
    Navigator.of(sheetContext).pop();
    // Complete before pumping the reverse transition, while State is mounted.
    records.gate!.complete();
    await tester.pump();
    await finishRoute(tester);
    expect(records.saved, hasLength(1));
    expect(find.text('新增记录'), findsOneWidget);
    expect(find.byType(RecordSheet), findsNothing);
    expect(observer.activeForms, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('相册异步返回时已关闭的表单不会读取已释放的ref', (tester) async {
    photos.gallery = Completer<List<PendingPhoto>>();
    await mount(tester);
    await tapVisible(tester, find.text('添加照片'));
    await tapVisible(tester, find.text('相册'));
    await closeSheet(tester);
    expect(observer.activeForms, isEmpty);
    photos.gallery!.complete(<PendingPhoto>[
      PendingPhoto(sourceName: 'late.jpg', bytes: Uint8List(0)),
    ]);
    await tester.pump();
    expect(find.text('新增记录'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

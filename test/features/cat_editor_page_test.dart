import 'dart:async';
import 'dart:typed_data';

import 'package:cat_app/core/theme/app_theme.dart';
import 'package:cat_app/core/theme/colors.dart';
import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/cat_draft.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/photo/photo_store.dart';
import 'package:cat_app/data/providers.dart';
import 'package:cat_app/data/repositories/cat_repository.dart';
import 'package:cat_app/data/repositories/record_repository.dart';
import 'package:cat_app/data/services/cat_profile_service.dart';
import 'package:cat_app/features/cat/cat_editor_controller.dart';
import 'package:cat_app/features/cat/avatar_crop_page.dart';
import 'package:cat_app/features/cat/cat_editor_page.dart';
import 'package:cat_app/features/home/tile_edit_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;

import '../helpers/test_db.dart';
import '../data/photo_store_test.dart' show MemoryPhotoStore;

void main() {
  late AppDatabase db;
  late _PageCatService service;
  late _PageCats repository;
  late _PickerPhotos photos;
  late ProviderContainer container;

  setUp(() async {
    db = createTestDatabase();
    repository = _PageCats(db);
    photos = _PickerPhotos();
    service = _PageCatService(repository, db);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        catRepositoryProvider.overrideWithValue(repository),
        photoStoreProvider.overrideWithValue(photos),
        catProfileServiceProvider.overrideWithValue(service),
      ],
    );
    container.listen(catsProvider, (_, _) {});
    await container.read(catsProvider.future);
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> open(
    WidgetTester tester, {
    String? catId,
    double textScale = 1,
    bool pushFromHome = false,
  }) async {
    final String target = catId == null ? '/cats/new' : '/cats/$catId/edit';
    final GoRouter router = GoRouter(
      initialLocation: pushFromHome ? '/' : target,
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('首页')),
        ),
        GoRoute(path: '/cats/new', builder: (_, _) => const CatEditorPage()),
        GoRoute(
          path: '/cats/:id/edit',
          builder: (_, GoRouterState state) =>
              CatEditorPage(catId: state.pathParameters['id']),
        ),
        GoRoute(
          path: '/cats/:id',
          builder: (_, GoRouterState state) =>
              Scaffold(body: Text('档案 ${state.pathParameters['id']}')),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: buildAppTheme(
            brightness: Brightness.light,
            accent: catThemePalette.first,
          ),
          builder: (BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    if (pushFromHome) {
      unawaited(router.push(target));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    }
    await tester.runAsync(() async {
      try {
        await container
            .read(catEditorControllerProvider(catId).future)
            .timeout(const Duration(seconds: 3));
      } catch (_) {}
      if (catId != null) {
        await container
            .read(catProvider(catId).future)
            .timeout(const Duration(seconds: 3));
      }
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      router.dispose();
    });
  }

  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  testWidgets('only name is required and creation selects the new cat', (
    WidgetTester tester,
  ) async {
    await open(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('cat-name')),
      '  花花  ',
    );
    await save(tester);
    final List<Cat> cats =
        await tester.runAsync(() => repository.watchAll().first) ?? <Cat>[];
    expect(cats.single.name, '花花');
    expect(container.read(selectedCatIdProvider), cats.single.id);
    expect(find.text('档案 ${cats.single.id}'), findsOneWidget);
  });

  testWidgets('failure keeps entered fields and permits another save', (
    WidgetTester tester,
  ) async {
    service.failSave = true;
    await open(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('cat-name')),
      '花花',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('cat-breed')),
      '中华田园猫',
    );
    await save(tester);
    expect(find.text('保存失败，资料已保留，请重试'), findsOneWidget);
    expect(
      container
          .read(catEditorControllerProvider(null))
          .requireValue
          .draft
          .breed,
      '中华田园猫',
    );
    service.failSave = false;
    await save(tester);
    final List<Cat> cats =
        await tester.runAsync(() => repository.watchAll().first) ?? <Cat>[];
    expect(cats.single.breed, '中华田园猫');
  });

  testWidgets('back confirms unsaved changes and can continue editing', (
    WidgetTester tester,
  ) async {
    await open(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('cat-name')),
      '花花',
    );
    await tester.tap(find.byTooltip('返回'));
    await tester.pump();

    expect(find.text('放弃未保存的更改？'), findsOneWidget);
    await tester.tap(find.text('继续编辑'));
    await tester.pump();
    expect(find.byType(CatEditorPage), findsOneWidget);
    expect(find.text('花花'), findsOneWidget);

    await tester.tap(find.byTooltip('返回'));
    await tester.pump();
    await tester.tap(find.text('放弃更改'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('首页'), findsOneWidget);
  });

  testWidgets('system back confirms unsaved changes', (WidgetTester tester) async {
    await open(tester, pushFromHome: true);
    await tester.enterText(
      find.byKey(const ValueKey<String>('cat-name')),
      '花花',
    );
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();

    expect(find.text('放弃未保存的更改？'), findsOneWidget);
    await tester.tap(find.text('继续编辑'));
    await tester.pump();
    expect(find.byType(CatEditorPage), findsOneWidget);
    expect(find.text('花花'), findsOneWidget);
  });

  testWidgets('all editable profile values map into saved row', (
    WidgetTester tester,
  ) async {
    final Cat cat = await repository.create(name: '原名');
    await open(tester, catId: cat.id);
    container
        .read(catEditorControllerProvider(cat.id).notifier)
        .replaceDraft(
          CatDraft.fromCat(cat).copyWith(
            name: '新名字',
            gender: Gender.female,
            isNeutered: true,
            themeColorIndex: 5,
            breed: '布偶猫',
            birthday: DateTime(2022, 3, 4),
            adoptedAt: DateTime(2022, 6, 7),
          ),
        );
    await tester.pump();
    await save(tester);
    final Cat? saved = await tester.runAsync<Cat?>(
      () => repository.getById(cat.id),
    );
    expect(saved!.name, '新名字');
    expect(saved.gender, Gender.female);
    expect(saved.isNeutered, isTrue);
    expect(saved.themeColorIndex, 5);
    expect(saved.breed, '布偶猫');
    expect(saved.birthday, DateTime(2022, 3, 4).millisecondsSinceEpoch);
    expect(saved.adoptedAt, DateTime(2022, 6, 7).millisecondsSinceEpoch);
  });

  testWidgets('confirmed avatar enters draft and can be removed', (
    WidgetTester tester,
  ) async {
    photos.selected = PendingPhoto(
      sourceName: 'cat.png',
      bytes: Uint8List.fromList(
        img.encodePng(img.Image(width: 80, height: 40)),
      ),
    );
    await open(tester);
    await tester.tap(find.text('选择头像'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(AvatarCropPage), findsOneWidget);
    await tester.tap(find.text('使用头像'));
    for (int frame = 0; frame < 4; frame++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    final CatAvatarChange avatar = container
        .read(catEditorControllerProvider(null))
        .requireValue
        .draft
        .avatarChange;
    expect(avatar, isA<ReplaceCatAvatar>());
    final img.Image output = img.decodeJpg(
      (avatar as ReplaceCatAvatar).photo.bytes,
    )!;
    expect((output.width, output.height), (512, 512));
    await tester.tap(find.text('移除头像'));
    await tester.pump();
    expect(
      container
          .read(catEditorControllerProvider(null))
          .requireValue
          .draft
          .avatarChange,
      isA<RemoveCatAvatar>(),
    );
  });

  testWidgets('missing cat has a recoverable home action', (
    WidgetTester tester,
  ) async {
    await open(tester, catId: 'missing');
    expect(find.text('这只猫咪不存在或已被删除'), findsOneWidget);
    await tester.tap(find.text('返回首页'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('首页'), findsOneWidget);
  });

  testWidgets('320 wide form remains usable at twice the text size', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await open(tester, textScale: 2);
    await tester.enterText(
      find.byKey(const ValueKey<String>('cat-name')),
      '花花',
    );
    await tester.ensureVisible(find.text('主题颜色'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('保存'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'delete preview counts records; failure retains page and selection',
    (WidgetTester tester) async {
      final Cat cat = await repository.create(name: '花花');
      repository.recordCounts[cat.id] = 1;
      container.read(selectedCatIdProvider.notifier).select(cat.id);
      container.read(tileEditModeProvider.notifier).enter();
      service.failDelete = true;
      await open(tester, catId: cat.id);
      await tester.ensureVisible(find.text('删除猫咪'));
      await tester.tap(find.text('删除猫咪'));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      await tester.pump();
      expect(find.textContaining('将同时删除 1 条记录'), findsOneWidget);
      await tester.tap(find.text('确认删除'));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('删除失败，资料已保留，请重试'), findsOneWidget);
      expect(container.read(selectedCatIdProvider), cat.id);
      expect(container.read(tileEditModeProvider), isTrue);
    },
  );

  for (final int index in <int>[1, 2]) {
    testWidgets(
      'deleting current cat at index $index selects adjacent and exits edit mode',
      (WidgetTester tester) async {
        final CatRepository cats = repository;
        final List<Cat> before = <Cat>[
          await cats.create(name: '第一只'),
          await cats.create(name: '第二只'),
          await cats.create(name: '第三只'),
        ];
        final Cat cat = before[index];
        container.read(selectedCatIdProvider.notifier).select(cat.id);
        container.read(tileEditModeProvider.notifier).enter();
        await open(tester, catId: cat.id);
        await tester.ensureVisible(find.text('删除猫咪'));
        await tester.tap(find.text('删除猫咪'));
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 40));
        });
        await tester.pump();
        await tester.tap(find.text('确认删除'));
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 40));
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          container.read(selectedCatIdProvider),
          before[index == 1 ? 2 : 1].id,
        );
        expect(container.read(tileEditModeProvider), isFalse);
        expect(find.text('首页'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'canceling deletion preserves rows and deleting another cat preserves selection',
    (WidgetTester tester) async {
      final Cat selected = await repository.create(name: '选中的猫');
      final Cat other = await repository.create(name: '另一只猫');
      container.read(selectedCatIdProvider.notifier).select(selected.id);
      await open(tester, catId: other.id);
      await tester.ensureVisible(find.text('删除猫咪'));
      await tester.tap(find.text('删除猫咪'));
      await tester.pump();
      await tester.tap(find.text('取消'));
      for (int frame = 0; frame < 4; frame++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(repository.rows, hasLength(2));
      await tester.tap(find.text('删除猫咪'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('确认删除'));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      for (int frame = 0; frame < 4; frame++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(repository.rows, hasLength(1));
      expect(container.read(selectedCatIdProvider), selected.id);
      expect(find.text('首页'), findsOneWidget);
    },
  );

  testWidgets('deleting final cat clears explicit selection and returns home', (
    WidgetTester tester,
  ) async {
    final Cat cat = await repository.create(name: '花花');
    container.read(selectedCatIdProvider.notifier).select(cat.id);
    await open(tester, catId: cat.id);
    await tester.ensureVisible(find.text('删除猫咪'));
    await tester.tap(find.text('删除猫咪'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    });
    await tester.pump();
    await tester.tap(find.text('确认删除'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(container.read(selectedCatIdProvider), isNull);
    expect(find.text('首页'), findsOneWidget);
  });
}

/// UI behavior uses immediate streams; persistence is covered by service tests.
class _PageCats extends CatRepository {
  _PageCats(super.db);

  final List<Cat> rows = <Cat>[];
  final Map<String, int> recordCounts = <String, int>{};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  @override
  Stream<List<Cat>> watchAll() async* {
    yield List<Cat>.of(rows);
    await for (final _ in _changes.stream) {
      yield List<Cat>.of(rows);
    }
  }

  @override
  Stream<Cat?> watchById(String id) async* {
    yield await getById(id);
    await for (final _ in _changes.stream) {
      yield await getById(id);
    }
  }

  @override
  Future<Cat?> getById(String id) async {
    for (final Cat cat in rows) {
      if (cat.id == id) return cat;
    }
    return null;
  }

  @override
  Future<Cat> create({
    required String name,
    int themeColorIndex = 0,
    DateTime? birthday,
    Gender gender = Gender.unknown,
    String? breed,
    bool isNeutered = false,
    DateTime? adoptedAt,
    String? avatarPath,
    Map<String, int>? defaultIntervals,
  }) async {
    final Cat cat = Cat(
      id: 'cat-${rows.length}',
      name: name,
      themeColorIndex: themeColorIndex,
      birthday: birthday?.millisecondsSinceEpoch,
      gender: gender,
      breed: breed,
      isNeutered: isNeutered,
      adoptedAt: adoptedAt?.millisecondsSinceEpoch,
      avatarPath: avatarPath,
      sortOrder: rows.length,
      createdAt: 1,
      updatedAt: 1,
    );
    rows.add(cat);
    _changes.add(null);
    return cat;
  }

  @override
  Future<Cat> update({
    required String id,
    required String name,
    required Gender gender,
    required bool isNeutered,
    required int themeColorIndex,
    required String? avatarPath,
    bool updateAvatar = true,
    DateTime? birthday,
    String? breed,
    DateTime? adoptedAt,
  }) async {
    final int index = rows.indexWhere((Cat cat) => cat.id == id);
    final Cat before = rows[index];
    final Cat cat = Cat(
      id: id,
      name: name,
      gender: gender,
      isNeutered: isNeutered,
      themeColorIndex: themeColorIndex,
      avatarPath: updateAvatar ? avatarPath : before.avatarPath,
      birthday: birthday?.millisecondsSinceEpoch,
      breed: breed,
      adoptedAt: adoptedAt?.millisecondsSinceEpoch,
      sortOrder: before.sortOrder,
      createdAt: before.createdAt,
      updatedAt: 2,
    );
    rows[index] = cat;
    _changes.add(null);
    return cat;
  }

  @override
  Future<CatDeletionPreview> deletionPreview(String catId) async =>
      CatDeletionPreview(recordCount: recordCounts[catId] ?? 0);

  @override
  Future<DeletedCatData> softDeleteCascade(String catId) async {
    final Cat cat = (await getById(catId))!;
    rows.removeWhere((Cat row) => row.id == catId);
    _changes.add(null);
    return DeletedCatData(
      cat: cat,
      recordCount: recordCounts[catId] ?? 0,
      photoPaths: const <String>{},
    );
  }
}

class _PageCatService extends CatProfileService {
  _PageCatService(_PageCats cats, AppDatabase db)
    : super(cats, RecordRepository(db), MemoryPhotoStore());

  bool failSave = false;
  bool failDelete = false;

  @override
  Future<Cat> create(
    CatDraft draft, {
    required DateTime today,
    Map<String, int>? defaultIntervals,
  }) {
    if (failSave) return Future<Cat>.error(StateError('forced save failure'));
    return super.create(
      draft,
      today: today,
      defaultIntervals: defaultIntervals,
    );
  }

  @override
  Future<DeletedCatData> delete(String catId) {
    if (failDelete) {
      return Future<DeletedCatData>.error(StateError('forced delete failure'));
    }
    return super.delete(catId);
  }
}

class _PickerPhotos extends MemoryPhotoStore {
  PendingPhoto? selected;

  @override
  Future<List<PendingPhoto>> pickGallery({required int maxCount}) async =>
      selected == null ? <PendingPhoto>[] : <PendingPhoto>[selected!];
}

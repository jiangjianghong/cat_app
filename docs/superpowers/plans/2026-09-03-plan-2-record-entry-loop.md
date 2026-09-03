# 录入闭环 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在现有首页和 Drift 基础上完成 16 种记录的统一录入、分类抽屉、照片本地持久化与保存回流。

**Architecture:** `RecordSheet` 只负责共享壳和动画，6 个表单 Widget 只编辑 `RecordDraft`；`RecordFormController` 负责状态与校验；`RecordSubmissionService` 编排 `PhotoStore` 与 `RecordRepository`，数据库写入失败时补偿删除照片。首页磁贴和分类抽屉都通过同一 `openRecordSheet` 入口。

**Tech Stack:** Flutter 3.44.8 / Dart 3.12.2 · Drift · Riverpod 3 · flutter_animate · image_picker · flutter_image_compress · image · idb_shim · path · uuid

## Global Constraints

- 所有数据库写操作只能经过 Repository 层，UI 不得直接访问 Drift 表。
- 每条记录最多 6 张照片；正式照片路径固定为 `photos/<uuid>.jpg`。
- 移动端照片压缩最长边不超过 1600 pixels、JPEG quality 85；Windows/Linux/Web 使用纯 Dart `image` 回退。
- 照片数据库写入失败时必须删除本次已写入的全部正式照片；取消弹窗不产生正式文件。
- 数值范围：体重 0.5–15.0 kg、体温 35.0–42.0 ℃，步长 0.1。
- 历史芯片按最近使用时间去重排序，最多 6 项。
- 记录表单按 `RecordFormKind` 复用 6 个 Widget，不为 16 种类型复制表单壳。
- 抽屉是首页 Stack 内悬浮面板，支持 64 logical pixels 把手态、可用高度 52% 半屏态和 SafeArea 内全屏态。
- 首页磁贴总容量为 8 格；wide 占 2 格、small 占 1 格；本阶段新增磁贴默认 small，尺寸编辑留到里程碑 4。
- 所有新增行为先写一个会失败的测试，确认失败原因后再写最小实现。
- 本阶段不实现已有记录编辑、详情页、拖拽排序、提醒通知、档案编辑和导出导入。

---

## 文件与职责映射

### 新增文件

- `lib/data/photo/pending_photo.dart`：临时照片不可变值对象。
- `lib/data/photo/photo_store.dart`：平台无关的照片选择、压缩、持久化和清理接口。
- `lib/data/photo/photo_store_io.dart`：移动端/桌面文件存储实现。
- `lib/data/photo/photo_store_web.dart`：Web IndexedDB 实现。
- `lib/data/models/record_draft.dart`：不可变录入草稿与字段更新。
- `lib/data/models/record_validation.dart`：稳定校验错误类型和中文文案映射。
- `lib/data/services/record_submission_service.dart`：照片与记录的补偿式提交。
- `lib/data/services/record_form_controller.dart`：Riverpod family Notifier。
- `lib/features/record/forms/numeric_form.dart`：体重/体温滚筒。
- `lib/features/record/forms/chips_form.dart`：历史芯片与输入。
- `lib/features/record/forms/segmented_form.dart`：疫苗分段。
- `lib/features/record/forms/time_only_form.dart`：洗澡等纯时间表单。
- `lib/features/record/forms/narrative_form.dart`：心情、正文与照片。
- `lib/features/record/forms/composite_form.dart`：异常类型、描述与照片。
- `lib/features/record/record_sheet.dart`：统一弹窗壳、日期、备注、照片与保存反馈。
- `lib/features/drawer/category_drawer.dart`：分类抽屉三档拖拽和行操作。
- `lib/core/utils/haptics.dart`：可注入触觉接口及真实实现。
- `lib/core/widgets/wheel_picker.dart`：通用滚筒封装。
- `lib/core/widgets/chip_row.dart`：历史芯片横向滚动。
- `lib/core/widgets/paw_particles.dart`：单 CustomPainter 猫爪粒子。
- `test/data/photo_store_test.dart`、`test/data/record_draft_test.dart`、`test/data/record_submission_service_test.dart`、`test/data/record_form_controller_test.dart`。
- `test/features/record_forms_test.dart`、`test/features/record_sheet_test.dart`、`test/features/category_drawer_test.dart`。

### 修改文件

- `pubspec.yaml` / `pubspec.lock`：新增照片依赖。
- `lib/data/models/record_type.dart`：补充表单标签、选项、照片和时分元数据。
- `lib/data/repositories/record_repository.dart`：历史芯片、照片引用读取和记录删除的读接口准备。
- `lib/data/providers.dart`：注册 PhotoStore、提交服务、表单 family provider。
- `lib/features/home/widgets/tile_grid.dart`、`tile_card.dart`：给磁贴提供点击来源矩形和打开回调。
- `lib/features/home/home_page.dart`：Stack 组装抽屉和统一弹窗入口。
- `lib/main.dart`：启动后异步执行照片孤儿清理。

---

## Task 1: 照片依赖、临时照片和平台存储

**Files:**

- Modify: `pubspec.yaml`
- Create: `lib/data/photo/pending_photo.dart`
- Create: `lib/data/photo/photo_store.dart`
- Create: `lib/data/photo/photo_store_io.dart`
- Create: `lib/data/photo/photo_store_web.dart`
- Create: `test/data/photo_store_test.dart`

**Interfaces:**

```dart
class PendingPhoto {
  const PendingPhoto({required this.sourceName, required this.bytes});
  final String sourceName;
  final Uint8List bytes;
}

abstract interface class PhotoStore {
  Future<List<PendingPhoto>> pickGallery({required int maxCount});
  Future<PendingPhoto?> pickCamera();
  Future<Uint8List?> readBytes(String relativePath);
  Future<List<String>> commit(Iterable<PendingPhoto> photos);
  Future<void> delete(String relativePath);
  Future<void> deleteMany(Iterable<String> relativePaths);
  Future<void> cleanOrphans(Set<String> referencedPaths);
}
```

- [ ] **Step 1: Add dependencies and write failing tests**

Add `image_picker`, `flutter_image_compress`, `image`, `idb_shim`, and `path` with `flutter pub add`. Create an in-memory fake store test that expects a committed 2000×1000 image to be readable as JPEG with dimensions 1600×800, stores a UUID path under `photos/`, deletes paths, and removes unreferenced files.

```dart
test('commit 压缩最长边到 1600 并返回逻辑路径', () async {
  final PhotoStore store = MemoryPhotoStore();
  final PendingPhoto source = PendingPhoto(
    sourceName: 'raw.png',
    bytes: makeRgbPng(width: 2000, height: 1000),
  );

  final List<String> paths = await store.commit(<PendingPhoto>[source]);

  expect(paths, hasLength(1));
  expect(paths.single, matches(RegExp(r'^photos/[0-9a-f-]+\.jpg$')));
  final Uint8List bytes = (await store.readBytes(paths.single))!;
  expect(decodeJpeg(bytes).width, 1600);
  expect(decodeJpeg(bytes).height, 800);
});
```

Run: `flutter test test/data/photo_store_test.dart -v`

Expected: FAIL because `PendingPhoto`, `PhotoStore`, `MemoryPhotoStore`, and compression implementation do not exist.

- [ ] **Step 2: Implement the minimal cross-platform storage**

Use conditional imports in `photo_store.dart`: IO implementation stores bytes under `getApplicationDocumentsDirectory()/photos`; Web implementation stores bytes in an `idb_shim` object store named `photos`. Both implementations must create UUID filenames, decode with `image`, correct EXIF orientation when available, resize only when the longest edge exceeds 1600, encode JPEG quality 85, and expose logical paths only.

Use a `MemoryPhotoStore` test double in the test file implementing the same interface; do not add a test-only production API.

- [ ] **Step 3: Run tests and analyze**

Run: `flutter test test/data/photo_store_test.dart -v` and `flutter analyze`

Expected: the photo store tests pass and analysis reports no issues.

- [ ] **Step 4: Commit**

```bash
git add pubspec.yaml pubspec.lock lib/data/photo test/data/photo_store_test.dart
git commit -m "feat: add cross-platform photo store"
```

## Task 2: RecordType 表单元数据与草稿模型

**Files:**

- Modify: `lib/data/models/record_type.dart`
- Create: `lib/data/models/record_draft.dart`
- Create: `lib/data/models/record_validation.dart`
- Create: `test/data/record_draft_test.dart`

**Interfaces:**

```dart
class RecordOption {
  const RecordOption({required this.key, required this.label, required this.icon});
  final String key;
  final String label;
  final IconData icon;
}

class RecordDraft {
  const RecordDraft({
    required this.catId,
    required this.type,
    required this.occurredAt,
    this.numValue,
    this.textValue,
    this.extra = const <String, Object?>{},
    this.note,
    this.pendingPhotos = const <PendingPhoto>[],
    this.isSubmitting = false,
  });

  factory RecordDraft.initial({
    required String catId,
    required RecordType type,
    required DateTime now,
    double? initialNumValue,
  });

  final String catId;
  final RecordType type;
  final DateTime occurredAt;
  final double? numValue;
  final String? textValue;
  final Map<String, Object?> extra;
  final String? note;
  final List<PendingPhoto> pendingPhotos;
  final bool isSubmitting;

  RecordDraft copyWith({...});
  String? get vaccineKind;
  String? get mood;
  String? get anomalyKind;
}

class RecordValidation {
  const RecordValidation(this.errors);
  final Map<String, String> errors;
  bool get isValid => errors.isEmpty;
}

RecordValidation validateRecordDraft(RecordDraft draft, DateTime now);
```

- [ ] **Step 1: Write failing metadata and draft tests**

Cover: numeric defaults (weight 4.0, temperature 38.5), copyWith immutability, whitespace normalization, vaccine options, mood/anomaly options, future timestamps, numeric bounds, diary requiring mood/body/photo, and anomaly `other` requiring description.

```dart
test('日记只有心情、正文或照片之一即可通过', () {
  final RecordDraft draft = RecordDraft.initial(
    catId: 'cat', type: RecordType.diary, now: fixedNow,
  ).copyWith(extra: <String, Object?>{'mood': 'happy'});
  expect(validateRecordDraft(draft, fixedNow).isValid, isTrue);
});

test('体重超出范围时返回稳定错误键', () {
  final RecordDraft draft = RecordDraft.initial(
    catId: 'cat', type: RecordType.weight, now: fixedNow,
  ).copyWith(numValue: 20);
  expect(validateRecordDraft(draft, fixedNow).errors['numValue'], '请输入 0.5–15.0 kg');
});
```

Run: `flutter test test/data/record_draft_test.dart -v`

Expected: FAIL because new metadata and model types are absent.

- [ ] **Step 2: Implement metadata and immutable draft**

Add `entryLabel`, `entryHint`, `options`, `allowsPhotos`, and `requiresExpandedTime` to `RecordType`. Use the exact keys from the design: vaccine `trivalent/rabies/quadrivalent/other`; mood `happy/calm/cuddly/sleepy/unwell`; anomaly `vomiting/softStool/appetiteLoss/lowEnergy/other`. Store normalized `note` and type-specific values without exposing mutable maps/lists.

- [ ] **Step 3: Run tests and commit**

Run: `flutter test test/data/record_draft_test.dart -v`

```bash
git add lib/data/models/record_type.dart lib/data/models/record_draft.dart lib/data/models/record_validation.dart test/data/record_draft_test.dart
git commit -m "feat: add record draft and form metadata"
```

## Task 3: Repository history and compensating submission service

**Files:**

- Modify: `lib/data/repositories/record_repository.dart`
- Create: `lib/data/services/record_submission_service.dart`
- Create: `test/data/record_submission_service_test.dart`

**Interfaces:**

```dart
Stream<List<String>> watchRecentTextValues(
  String catId,
  RecordType type, {
  int limit = 6,
});

Future<CatRecord> submit(RecordDraft draft);
```

- [ ] **Step 1: Write failing repository and rollback tests**

Verify text values are trimmed, deduplicated by most recent `occurredAt`, isolated by cat/type, and capped at 6. Verify successful submit persists `numValue`, `textValue`, `extraJson.note`, type-specific `extra`, and `photoPaths`. Configure a fake `PhotoStore` to fail after writing two files and assert both files are deleted and no record exists.

```dart
test('数据库失败时删除本次已写入照片且不留记录', () async {
  final FailingPhotoStore photos = FailingPhotoStore(writeCount: 2);
  final RecordSubmissionService service = RecordSubmissionService(records, photos);
  final RecordDraft draft = RecordDraft.initial(
    catId: catId, type: RecordType.diary, now: fixedNow,
  ).copyWith(
    textValue: '今天晒太阳',
    pendingPhotos: <PendingPhoto>[fakePhoto('a'), fakePhoto('b')],
  );

  await expectLater(service.submit(draft), throwsA(isA<RecordSubmissionException>()));
  expect(photos.deleted, containsAll(<String>['photos/a.jpg', 'photos/b.jpg']));
  expect(await records.watchAllForCat(catId).first, isEmpty);
});
```

Run: `flutter test test/data/record_submission_service_test.dart -v`

Expected: FAIL because the history query and service do not exist.

- [ ] **Step 2: Implement query and submission orchestration**

Use a Drift custom query or in-memory grouping after a bounded ordered query; never read the table from UI. Build the `extra` map by merging type-specific keys with `note` only when nonblank. Call `PhotoStore.commit` first, then `RecordRepository.add`; on any exception call `deleteMany` for returned paths and rethrow a typed exception.

- [ ] **Step 3: Verify and commit**

Run: `flutter test test/data/record_submission_service_test.dart -v` and `flutter test`

```bash
git add lib/data/repositories/record_repository.dart lib/data/services/record_submission_service.dart test/data/record_submission_service_test.dart
git commit -m "feat: add record submission transaction"
```

## Task 4: Riverpod form controller and injectable haptics

**Files:**

- Create: `lib/core/utils/haptics.dart`
- Create: `lib/data/services/record_form_controller.dart`
- Modify: `lib/data/providers.dart`
- Create: `test/data/record_form_controller_test.dart`

**Interfaces:**

```dart
abstract interface class Haptics {
  Future<void> selectionClick();
}

final recordFormProvider = NotifierProvider.family<
    RecordFormController, RecordDraft, RecordFormArgs>(RecordFormController.new);

class RecordFormArgs {
  const RecordFormArgs({required this.catId, required this.type, required this.initialNow});
  final String catId;
  final RecordType type;
  final DateTime initialNow;
}

class RecordFormController extends FamilyNotifier<RecordDraft, RecordFormArgs> {
  void setNumValue(double? value);
  void setTextValue(String? value);
  void setOccurredAt(DateTime value);
  void setExtra(String key, Object? value);
  void setNote(String? value);
  void addPendingPhotos(Iterable<PendingPhoto> photos);
  void removePendingPhoto(int index);
  Future<CatRecord> submit();
}
```

- [ ] **Step 1: Write failing controller tests**

Test that `setExtra` returns a fresh state, photo count is capped at 6, submit sets `isSubmitting`, rejects invalid drafts without calling the service, and restores `isSubmitting: false` after success or failure. Inject a fake service and fake Haptics implementation.

Run: `flutter test test/data/record_form_controller_test.dart -v`

Expected: FAIL because the provider and controller are absent.

- [ ] **Step 2: Implement provider/controller**

Register `RecordSubmissionService` and `PhotoStore` providers. Keep the controller as the only place that calls validation and submission. Map errors to stable keys (`numValue`, `occurredAt`, `textValue`, `option`, `diary`, `photos`) while the sheet supplies Chinese labels.

- [ ] **Step 3: Verify and commit**

Run: `flutter test test/data/record_form_controller_test.dart -v` and `flutter analyze`

```bash
git add lib/core/utils/haptics.dart lib/data/services/record_form_controller.dart lib/data/providers.dart test/data/record_form_controller_test.dart
git commit -m "feat: add record form controller"
```

## Task 5: 通用滚筒、芯片行和 6 种表单

**Files:**

- Create: `lib/core/widgets/wheel_picker.dart`
- Create: `lib/core/widgets/chip_row.dart`
- Create: `lib/features/record/forms/numeric_form.dart`
- Create: `lib/features/record/forms/chips_form.dart`
- Create: `lib/features/record/forms/segmented_form.dart`
- Create: `lib/features/record/forms/time_only_form.dart`
- Create: `lib/features/record/forms/narrative_form.dart`
- Create: `lib/features/record/forms/composite_form.dart`
- Create: `test/features/record_forms_test.dart`

**Interfaces:**

```dart
class WheelPicker extends StatefulWidget {
  const WheelPicker({required this.values, required this.value, required this.onChanged, required this.label, super.key});
  final List<String> values;
  final int value;
  final ValueChanged<int> onChanged;
  final String label;
}

Widget buildRecordFormBody({required RecordDraft draft, required WidgetRef ref});
```

- [ ] **Step 1: Write failing Widget tests**

Cover numeric weight/temperature ranges and displayed units, chips showing repository values and selecting a chip, segmented vaccine options, time-only no extra field, diary mood/body/photo controls, anomaly options, and wheel semantics.

```dart
testWidgets('numeric 表单显示体重单位并预定位最近值', (tester) async {
  final RecordDraft draft = RecordDraft.initial(
    catId: 'cat', type: RecordType.weight, now: fixedNow, initialNumValue: 4.2,
  );
  await tester.pumpWidget(testHarness(NumericForm(draft: draft)));
  expect(find.text('kg'), findsOneWidget);
  expect(find.text('4'), findsOneWidget);
  expect(find.text('2'), findsOneWidget);
});
```

Run: `flutter test test/features/record_forms_test.dart -v`

Expected: FAIL because the form widgets are absent.

- [ ] **Step 2: Implement shared widgets and form bodies**

`WheelPicker` must use `ListWheelScrollView.useDelegate`, `diameterRatio: 1.6`, `perspective: 0.004`, magnifier 1.25, accent capsule, and call injected `Haptics.selectionClick()` from `onSelectedItemChanged`. Numeric form splits a one-decimal value into integer and tenths wheels. Chips form consumes `watchRecentTextValues`. Other forms write only through the controller.

- [ ] **Step 3: Verify and commit**

Run: `flutter test test/features/record_forms_test.dart -v` and `flutter analyze`

```bash
git add lib/core/widgets/wheel_picker.dart lib/core/widgets/chip_row.dart lib/features/record/forms test/features/record_forms_test.dart
git commit -m "feat: add record form widgets"
```

## Task 6: 照片选择区、共享时间区和 RecordSheet

**Files:**

- Create: `lib/core/widgets/paw_particles.dart`
- Create: `lib/features/record/record_sheet.dart`
- Create: `test/features/record_sheet_test.dart`

**Interfaces:**

```dart
Future<void> showRecordSheet(
  BuildContext context, {
  required String catId,
  required RecordType type,
  Rect? sourceRect,
});
```

- [ ] **Step 1: Write failing sheet tests**

Test title and form selection, quick date labels, custom date expansion, future date error, note expansion, six-photo cap, remove-photo action, disabled save while submitting, failed save retaining the sheet, and success calling the close callback only after the checkmark state.

Run: `flutter test test/features/record_sheet_test.dart -v`

Expected: FAIL because `RecordSheet` and `showRecordSheet` do not exist.

- [ ] **Step 2: Implement shared sheet**

Use a `DraggableScrollableSheet`-compatible modal surface or a custom `OverlayEntry` with the source `Rect`; fallback to bottom scale/fade when no source rect exists. Keep the body scrollable and keyboard-safe. Implement quick dates while preserving time, three-wheel custom date with end-of-month clamping, optional time row, note under `extra.note`, platform-aware camera/gallery buttons, thumbnail bytes via `PhotoStore.readBytes`, and one `CustomPainter` for 15 paw particles. Respect `MediaQuery.disableAnimations` by replacing long transforms and particles with a 120 ms fade.

- [ ] **Step 3: Verify and commit**

Run: `flutter test test/features/record_sheet_test.dart -v`, `flutter test`, and `flutter analyze`

```bash
git add lib/core/widgets/paw_particles.dart lib/features/record/record_sheet.dart test/features/record_sheet_test.dart
git commit -m "feat: add unified record sheet"
```

## Task 7: 分类抽屉和磁贴操作

**Files:**

- Create: `lib/features/drawer/category_drawer.dart`
- Create: `test/features/category_drawer_test.dart`
- Modify: `lib/data/repositories/tile_repository.dart` only if an alive-type lookup helper is needed

**Interfaces:**

```dart
class CategoryDrawer extends ConsumerStatefulWidget {
  const CategoryDrawer({required this.catId, required this.onOpenRecord, super.key});
  final String catId;
  final ValueChanged<RecordType> onOpenRecord;
}
```

- [ ] **Step 1: Write failing drawer tests**

Cover all four category headers, all 16 rows exactly once, row click opening the requested type, add/remove state from the alive tile stream, 8-slot disabled message “先移除一个”, and drag snapping to the three heights.

Run: `flutter test test/features/category_drawer_test.dart -v`

Expected: FAIL because the drawer is absent.

- [ ] **Step 2: Implement drawer**

Place the panel in the home Stack. Use one `BackdropFilter` only while expanded; transform the home content to scale 0.94 and dim it. Use `AppCurves.spring` for snap animation, `RecordType.grouped` for sections, `TileRepository.add/remove` for the trailing action, and a local `GlobalKey`/`Rect` lookup to provide the record sheet source rect. New tiles use small size; animate add/remove with a single `AnimationController` and `CustomPainter` path.

- [ ] **Step 3: Verify and commit**

Run: `flutter test test/features/category_drawer_test.dart -v` and `flutter analyze`

```bash
git add lib/features/drawer/category_drawer.dart test/features/category_drawer_test.dart lib/data/repositories/tile_repository.dart
git commit -m "feat: add category drawer"
```

## Task 8: 首页接线与真实录入回流

**Files:**

- Modify: `lib/features/home/widgets/tile_grid.dart`
- Modify: `lib/features/home/home_page.dart`
- Modify: `lib/data/providers.dart`
- Modify: `lib/main.dart`
- Modify: `test/features/home_page_test.dart`

**Interfaces:**

```dart
typedef RecordSheetOpener = Future<void> Function({
  required String catId,
  required RecordType type,
  Rect? sourceRect,
});
```

- [ ] **Step 1: Write failing end-to-end Widget tests**

Add tests that tap the weight tile, see the weight sheet, save a different numeric value, and observe the tile update from the database stream. Add a drawer-to-sheet test and a diary photo draft test using a fake PhotoStore. Assert existing seed data remains available and no hardcoded tile value is used.

```dart
testWidgets('保存新体重后首页磁贴收到数据库新值', (tester) async {
  await tester.pumpWidget(appHarness());
  await tester.tap(find.text('体重'));
  await tester.pumpAndSettle();
  await tester.tap(find.bySemanticsLabel('保存'));
  await tester.pump(const Duration(milliseconds: 950));
  expect(find.text('4.3'), findsOneWidget);
});
```

Run: `flutter test test/features/home_page_test.dart -v`

Expected: FAIL because tiles have no record-sheet opener and no drawer is mounted.

- [ ] **Step 2: Implement home Stack and callbacks**

Pass `onOpenRecord` and `sourceRect` through `TileGrid` and its card. Mount `CategoryDrawer` at the bottom of the same Stack. Register providers with overrides in tests. In `main.dart`, start `PhotoStore.cleanOrphans` asynchronously after `runApp`; swallow/log cleanup errors without blocking startup.

- [ ] **Step 3: Verify and commit**

Run: `flutter test test/features/home_page_test.dart -v`, `flutter test`, `flutter analyze`

```bash
git add lib/features/home lib/data/providers.dart lib/main.dart test/features/home_page_test.dart
git commit -m "feat: connect record entry to home"
```

## Task 9: 平台配置与人工验收修复

**Files:**

- Modify: `android/app/src/main/AndroidManifest.xml`
- Modify: `ios/Runner/Info.plist`
- Modify: `windows/runner` only if build reveals required picker setup
- Modify: `web` only if IndexedDB initialization requires a bootstrap entry
- Create: `test/features/platform_photo_behavior_test.dart` if a platform branch needs regression coverage

- [ ] **Step 1: Write failing platform behavior tests**

Use `debugDefaultTargetPlatformOverride` or injectable capability providers to assert Android/iOS expose camera and gallery actions, while Windows/Linux/macOS/Web expose gallery/file actions only.

Run: `flutter test test/features/platform_photo_behavior_test.dart -v`

Expected: FAIL until capability selection is wired.

- [ ] **Step 2: Implement permissions and capability selection**

Add Android camera/read media permission declarations and iOS camera/photo usage descriptions. Do not render a camera button on desktop/Web. Map permission errors to “未获得相机/照片权限，可在系统设置中开启”.

- [ ] **Step 3: Verify**

Run:

```bash
flutter test
flutter analyze
flutter build windows --debug
flutter build apk --debug
flutter build web
```

Expected: all commands exit 0. If no Android SDK/device is available, record the exact environment limitation and still require the debug build command to complete when the SDK exists.

- [ ] **Step 4: Commit**

```bash
git add android ios windows web test/features/platform_photo_behavior_test.dart
git commit -m "chore: wire platform photo capabilities"
```

## Task 10: 全量验收与里程碑提交

**Files:**

- Modify: `docs/superpowers/plans/2026-09-03-plan-2-record-entry-loop.md` to mark completed steps only after evidence.
- Create: `.superpowers/sdd/progress.md` with one line per reviewed task.

- [ ] **Step 1: Run the complete verification set**

Run from the worktree root:

```bash
flutter test
flutter analyze
flutter build windows --debug
flutter build web
```

Run `flutter run -d windows` and manually verify:

1. 首页磁贴点击能从来源位置打开弹窗。
2. 抽屉三档拖拽、四类分组、添加/移除磁贴和 8 格提示正常。
3. 六种表单均可填写并保存。
4. 体重/体温滚筒有历史值预定位和每格触觉；日期、备注和照片区可用。
5. 保存失败保留草稿；成功后磁贴显示数据库新值。
6. Windows 文件选择可用；没有相机按钮。

Capture any remaining issue as a failing test and fix it before marking the task complete.

- [ ] **Step 2: Update plan and durable ledger**

Mark only verified checkboxes in this plan. Write `.superpowers/sdd/progress.md` entries in the form:

```text
Task 1: complete (commit <base7>..<head7>, tests <command>, review clean)
```

- [ ] **Step 3: Commit the verified milestone**

```bash
git add docs/superpowers/plans/2026-09-03-plan-2-record-entry-loop.md .superpowers/sdd/progress.md
git commit -m "chore: verify record entry loop milestone"
```

---

## Plan Self-Review

1. Spec coverage: architecture, six forms, shared date/note UI, drawer, source-rect animation, photo selection/compression/storage/rollback/orphan cleanup, accessibility, platform behavior, tests, and manual acceptance each map to one or more tasks.
2. Placeholder scan: no `TBD`, `TODO`, “implement later”, or unspecified error-handling steps are used.
3. Type consistency: `PendingPhoto`, `PhotoStore`, `RecordDraft`, `RecordValidation`, `RecordSubmissionService.submit`, `RecordFormController`, `RecordSheet`, `CategoryDrawer`, and `RecordSheetOpener` are introduced before consumers.
4. Scope check: record editing, reminders, details, and edit mode remain explicitly excluded; the plan covers only the approved milestone 3 loop.
5. Risk note: Web IndexedDB and platform-specific native compression are isolated behind `PhotoStore`; tests can use `MemoryPhotoStore` while platform builds verify the concrete backends.

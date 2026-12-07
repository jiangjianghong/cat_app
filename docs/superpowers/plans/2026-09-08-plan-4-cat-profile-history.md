# 里程碑 5：猫咪档案、历史与趋势 Implementation Plan

> **实施状态（2026-11-27）：** 本计划对应功能已接入，统一验收进行中；当前实现范围、计划差异与最终验收证据见[项目进度报告](../../PROJECT_STATUS.md)。实际实现保留 schema v1、四表及既有索引，不进行数据库迁移；`go_router` 固定为 17.5.0，以下 18.0.1 为原计划版本。下文保留原始步骤与提交建议，复选框不代表已完成提交或验收。

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 完成真实猫咪创建、编辑与删除，512×512 头像裁剪，档案与体重趋势，增长窗口时间线，16 种单类型历史统计，以及首页到这些能力的完整导航闭环。

**Architecture:** 保持现有 Drift 四表，不增加猫资料字段；Repository 提供稳定查询和原子写入，纯 Dart 模型负责容错展示与统计，`CatProfileService` 协调数据库和照片补偿。公共页面由 `go_router` 按稳定 `catId` 与 `RecordType.storageKey` 定位；裁剪页和记录详情仍使用临时页面或底部弹层。

**Tech Stack:** Flutter 3.44.8 / Dart 3.12.2、Drift 2.34.3、Riverpod 3.0.0、image 4.9.2、go_router 18.0.1、CustomPainter

**Spec:** `docs/superpowers/specs/2026-09-08-milestone-5-cat-profile-history-design.md`

---

## Global Constraints

- 所有数据库写入只能经过 Repository；Widget 不直接访问 Drift 表。
- 不增加猫资料列；本阶段只为稳定历史查询升级索引。
- 页面业务对象由路由中的 `catId` 获取，不以 `selectedCatProvider` 代替。
- `RecordType.storageKey` 是数据库和路由的唯一稳定 key。
- 所有列表采用 `occurredAt DESC, createdAt DESC, id ASC` 稳定排序。
- 时间范围按设备本地自然日计算，使用半开区间 `[start, end)`。
- 未知记录类型在 SQL 查询阶段排除，不能先占用分页窗口再由 UI 丢弃。
- 损坏 `extraJson` 或 `photoPaths` 只降级当前记录，不得使整页失败。
- 文件写入失败或数据库失败必须补偿；旧文件只在数据库成功后删除。
- 删除猫咪必须在一个 Drift 事务内软删除猫、记录、磁贴和提醒。
- 本里程碑不提供历史记录编辑、删除或医学判断。
- Widget 测试内等待 Drift Future 时使用 `tester.runAsync(...)`。
- 首页存在循环动画；相关测试用固定时长 `pump`，不用 `pumpAndSettle()`。
- 卸载含 `flutter_animate` 的树前先 `pump(const Duration(milliseconds: 1))`。
- `overrides:` 使用裸列表字面量，不写 `<Override>`。
- 每项行为先写失败测试，再写最小实现。
- 每次提交只暂存本任务明确列出的文件，永不暂存 `android/.kotlin/`。

## 文件与职责映射

### 新增文件

- `lib/data/models/history_range.dart`：30 天、90 天、全部范围及本地自然日边界。
- `lib/data/models/record_payload.dart`：统一容错解析 `extraJson` 与 `photoPaths`。
- `lib/data/models/record_presentation.dart`：数据库记录到只读历史展示模型。
- `lib/data/models/record_statistics.dart`：连续趋势、月度频次、平均间隔、类型分布和降采样纯函数。
- `lib/data/models/cat_draft.dart`：猫资料草稿、头像变更、规范化和校验。
- `lib/data/services/cat_profile_service.dart`：资料保存、头像补偿、级联删除和孤儿清理。
- `lib/features/cat/avatar_image_processor.dart`：EXIF 校正、裁剪坐标和 512×512 JPEG 输出。
- `lib/features/cat/avatar_crop_page.dart`：圆形裁剪交互。
- `lib/features/cat/cat_editor_controller.dart`：编辑状态、防重复保存和服务调用。
- `lib/features/cat/cat_editor_page.dart`：新增/编辑表单及删除入口。
- `lib/features/cat/cat_profile_providers.dart`：档案时间线窗口和体重范围 provider。
- `lib/features/cat/cat_profile_page.dart`：资料头、摘要、体重卡和时间线。
- `lib/features/cat/widgets/stored_photo.dart`：从逻辑路径读取照片并局部回退。
- `lib/features/cat/widgets/record_timeline.dart`：月份/日期分组和增长窗口触发。
- `lib/features/cat/widgets/weight_chart.dart`：趋势几何、CustomPainter、吸附和语义摘要。
- `lib/features/detail/record_type_detail_provider.dart`：单类型历史窗口及统计 provider。
- `lib/features/detail/record_type_detail_page.dart`：单类型摘要、统计、历史和新增入口。
- `lib/features/detail/record_detail_sheet.dart`：只读记录详情与照片浏览。
- `lib/features/detail/widgets/statistics_panel.dart`：按统计模型选择趋势、月度条和分布 UI。
- `lib/app/app_router.dart`：唯一 `GoRouter` 配置和可恢复错误页。
- `test/helpers/seed_test_data.dart`：仅测试使用的样例猫与记录。

### 修改或删除文件

- `pubspec.yaml`、`pubspec.lock`：固定加入 `go_router: 18.0.1`。
- `lib/data/repositories/record_repository.dart`：稳定历史窗口、范围和照片引用查询。
- `lib/data/repositories/cat_repository.dart`：响应式单猫、字段更新、删除预览和四表级联软删除。
- `lib/data/photo/photo_store_api.dart`：稳定图片解码异常。
- `lib/data/providers.dart`：单猫、照片字节和资料服务 provider。
- `lib/main.dart`：合并头像与记录照片引用后清理。
- `lib/app/app.dart`：迁移至 `MaterialApp.router`。
- `lib/features/home/home_page.dart`：移除生产种子并接入路由。
- `lib/features/home/widgets/cat_switcher.dart`：单猫显示、真实头像、档案和新增入口。
- `lib/features/home/widgets/tile_card.dart`、`tile_grid.dart`：历史按钮与回调透传。
- 删除 `lib/data/seed_service.dart`：正式运行不再自动创建示例猫。
- 扩展现有 data、home、tile 测试；新增各模型、服务、页面和路由测试。

## Task 1：稳定历史、范围和照片引用查询

**Files:**

- Modify: `lib/data/repositories/record_repository.dart:24-107`
- Create: `test/data/history_repository_test.dart`

**Interfaces:**

```dart
Stream<List<CatRecord>> watchTimeline(
  String catId, {
  int limit = 40,
});

Stream<List<CatRecord>> watchTypeHistory(
  String catId,
  RecordType type, {
  int limit = 40,
});

Stream<List<CatRecord>> watchRange(
  String catId,
  RecordType type, {
  DateTime? startInclusive,
  DateTime? endExclusive,
});

Future<Set<String>> referencedPhotoPathsForCat(String catId);
```

- [ ] **Step 1：写稳定排序与未知类型过滤的失败测试**

创建 `test/data/history_repository_test.dart`，复用 `createTestDatabase()`，固定 `now` 和 id。至少包含：同一 `occurredAt/createdAt` 按 id 升序、未知类型不占 `limit`、软删除过滤、单类型隔离、范围半开边界、单猫照片引用容错。

```dart
test('相同时间按 id 升序且未知类型不占窗口', () async {
  await insertRawRecord(id: 'r-z', type: 'futureType', occurredAt: 1000, createdAt: 2000);
  await insertRawRecord(id: 'r-c', type: 'weight', occurredAt: 1000, createdAt: 2000);
  await insertRawRecord(id: 'r-a', type: 'bath', occurredAt: 1000, createdAt: 2000);
  await insertRawRecord(id: 'r-b', type: 'vaccine', occurredAt: 1000, createdAt: 2000);

  final List<CatRecord> rows = await repository.watchTimeline(catId, limit: 3).first;

  expect(rows.map((CatRecord row) => row.id), <String>['r-a', 'r-b', 'r-c']);
});

test('范围查询使用 startInclusive 和 endExclusive', () async {
  await insertWeight(id: 'before', occurredAt: start.subtract(const Duration(milliseconds: 1)));
  await insertWeight(id: 'start', occurredAt: start);
  await insertWeight(id: 'last', occurredAt: end.subtract(const Duration(milliseconds: 1)));
  await insertWeight(id: 'end', occurredAt: end);

  final rows = await repository.watchRange(
    catId,
    RecordType.weight,
    startInclusive: start,
    endExclusive: end,
  ).first;

  expect(rows.map((row) => row.id), <String>['start', 'last']);
});
```

- [ ] **Step 2：运行测试，确认因新方法不存在而失败**

Run: `flutter test test/data/history_repository_test.dart`

Expected: FAIL，错误包含 `The method 'watchTimeline' isn't defined`。

- [ ] **Step 3：实现 Repository 查询**

增加私有稳定排序与已知类型 key：

```dart
static final List<String> _knownTypeKeys = RecordType.values
    .map((RecordType type) => type.storageKey)
    .toList(growable: false);

List<OrderClauseGenerator<Records>> get _historyOrder =>
    <OrderClauseGenerator<Records>>[
      (Records r) => OrderingTerm.desc(r.occurredAt),
      (Records r) => OrderingTerm.desc(r.createdAt),
      (Records r) => OrderingTerm.asc(r.id),
    ];
```

`watchTimeline` 的 where 必须包含 `r.type.isIn(_knownTypeKeys)`；`watchRange` 返回升序图表输入：`occurredAt ASC, createdAt ASC, id ASC`。`referencedPhotoPaths()` 与 `referencedPhotoPathsForCat()` 共用后续 Task 2 的解析函数；本任务先提取一个私有容错 `_photoPaths`，Task 2 再替换为公共解析器。

- [ ] **Step 4：保留现有 schema v1 与索引**

本规格明确“不做数据库迁移”，因此不修改 `schemaVersion`、表声明、`onCreate` 或 `database.g.dart`。现有 `(cat_id, type, occurred_at DESC)` 与 `(cat_id, deleted_at)` 索引继续服务过滤；`createdAt/id` 稳定 tie-break 由查询 `ORDER BY` 完成。若后续真实设备 profiling 证明时间线需要额外索引，应另立性能任务和迁移规格，不能夹带到里程碑 5。

- [ ] **Step 5：运行定向测试和 analyzer**

Run:

```bash
flutter test test/data/history_repository_test.dart
flutter test test/data/database_test.dart
flutter analyze
```

Expected: 全部 PASS；analyzer 输出 `No issues found!`。

- [ ] **Step 6：提交**

```bash
git add lib/data/repositories/record_repository.dart test/data/history_repository_test.dart
git commit -m "feat: add stable record history queries"
```

## Task 2：容错记录载荷与展示模型

**Files:**

- Create: `lib/data/models/record_payload.dart`
- Create: `lib/data/models/record_presentation.dart`
- Modify: `lib/data/repositories/record_repository.dart:88-107`
- Create: `test/data/record_presentation_test.dart`

**Interfaces:**

```dart
@immutable
class ParsedRecordPayload {
  const ParsedRecordPayload({required this.extra, required this.photoPaths});

  final Map<String, Object?> extra;
  final List<String> photoPaths;

  static ParsedRecordPayload parse(CatRecord record);
}

@immutable
class RecordPresentation {
  const RecordPresentation({
    required this.recordId,
    required this.catId,
    required this.type,
    required this.occurredAt,
    required this.primarySummary,
    required this.details,
    required this.photoPaths,
    this.note,
  });

  final String recordId;
  final String catId;
  final RecordType type;
  final DateTime occurredAt;
  final String primarySummary;
  final Map<String, String> details;
  final String? note;
  final List<String> photoPaths;

  static RecordPresentation? fromRecord(
    CatRecord record, {
    void Function(String message)? onDiagnostic,
  });
}
```

- [ ] **Step 1：写损坏 JSON、未知类型和 16 类型摘要的失败测试**

```dart
test('损坏 JSON 只降级当前日记记录', () {
  final CatRecord row = record(
    type: 'diary',
    extraJson: '{broken',
    photoPaths: 'not-a-list',
    textValue: '正文仍可读',
  );

  final RecordPresentation? result = RecordPresentation.fromRecord(row);

  expect(result, isNotNull);
  expect(result!.primarySummary, contains('正文仍可读'));
  expect(result.details['心情'], '未标记');
  expect(result.photoPaths, isEmpty);
  expect(result.note, isNull);
});

test('未知类型返回 null 并发出诊断', () {
  final List<String> diagnostics = <String>[];
  final result = RecordPresentation.fromRecord(
    record(type: 'futureType'),
    onDiagnostic: diagnostics.add,
  );

  expect(result, isNull);
  expect(diagnostics.single, contains('futureType'));
});
```

对 `RecordType.values` 参数化，断言每种类型至少产生非空 `primarySummary`。

- [ ] **Step 2：运行测试，确认因类型不存在而失败**

Run: `flutter test test/data/record_presentation_test.dart`

Expected: FAIL，错误包含 `Undefined class 'RecordPresentation'`。

- [ ] **Step 3：实现唯一 JSON 解析入口**

`ParsedRecordPayload.parse` 只接受 JSON object 和 string list；忽略空路径、非字符串键值和格式错误。Map 使用 `Map<String, Object?>.unmodifiable`，照片使用 `List<String>.unmodifiable`。

```dart
static ParsedRecordPayload parse(CatRecord record) {
  Map<String, Object?> extra = const <String, Object?>{};
  List<String> photos = const <String>[];
  try {
    final Object? decoded = jsonDecode(record.extraJson ?? 'null');
    if (decoded is Map) {
      extra = <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in decoded.entries)
          if (entry.key is String) entry.key! as String: entry.value,
      };
    }
  } on FormatException {
    // 当前记录退化，不传播到列表。
  }
  try {
    final Object? decoded = jsonDecode(record.photoPaths ?? 'null');
    if (decoded is List) {
      photos = decoded.whereType<String>().map((String value) => value.trim())
          .where((String value) => value.isNotEmpty).toList();
    }
  } on FormatException {
    // 当前记录照片为空。
  }
  return ParsedRecordPayload(
    extra: Map<String, Object?>.unmodifiable(extra),
    photoPaths: List<String>.unmodifiable(photos),
  );
}
```

- [ ] **Step 4：实现展示规则并复用解析器**

规则锁定：

- 体重/体温：`numValue` 保留一位小数并附 `numeric.unit`，缺值为“未记录数值”。
- chips：非空 `textValue`，否则“已记录”。
- 疫苗：`extra['vaccineKind']` 映射 `type.options`，未知为“其他”。
- time-only：主摘要“已完成”。
- 异常：`extra['anomalyKind']` 映射选项，缺失为“未分类”；描述放 details。
- 日记：`extra['mood']` 映射选项，缺失为“未标记”；正文仍保留。
- `extra['note']` 仅接受 trim 后非空字符串。
- `occurredAt` 用 `DateTime.fromMillisecondsSinceEpoch` 得到本地时间。

将 `RecordRepository.referencedPhotoPaths*` 改为使用 `ParsedRecordPayload.parse(row).photoPaths`，删除重复 JSON 解析。

- [ ] **Step 5：运行测试和 analyzer**

Run:

```bash
flutter test test/data/record_presentation_test.dart
flutter test test/data/history_repository_test.dart
flutter analyze
```

Expected: 全部 PASS；无 analyzer 问题。

- [ ] **Step 6：提交**

```bash
git add lib/data/models/record_payload.dart lib/data/models/record_presentation.dart lib/data/repositories/record_repository.dart test/data/record_presentation_test.dart
git commit -m "feat: add tolerant record presentation"
```

## Task 3：历史范围、统计和绘图降采样

**Files:**

- Create: `lib/data/models/history_range.dart`
- Create: `lib/data/models/record_statistics.dart`
- Create: `test/data/record_statistics_test.dart`

**Interfaces:**

```dart
enum HistoryRange { days30, days90, all }

@immutable
class HistoryBounds {
  const HistoryBounds({this.startInclusive, this.endExclusive});
  final DateTime? startInclusive;
  final DateTime? endExclusive;
}

HistoryBounds boundsForRange(HistoryRange range, DateTime now);

sealed class RecordStatistics {
  const RecordStatistics();
}

final class NumericStatistics extends RecordStatistics {
  const NumericStatistics({
    required this.points,
    required this.latest,
    required this.previousDelta,
    required this.minimum,
    required this.maximum,
  });
  final List<NumericPoint> points;
  final double? latest;
  final double? previousDelta;
  final double? minimum;
  final double? maximum;
}

final class FrequencyStatistics extends RecordStatistics {
  const FrequencyStatistics({
    required this.months,
    required this.latestAt,
    required this.averageIntervalDays,
  });
  final List<MonthCount> months;
  final DateTime? latestAt;
  final double? averageIntervalDays;
}

final class CategoricalStatistics extends RecordStatistics {
  const CategoricalStatistics({required this.activity, required this.distribution});
  final FrequencyStatistics activity;
  final List<CategoryCount> distribution;
}

RecordStatistics buildRecordStatistics({
  required RecordType type,
  required List<RecordPresentation> records,
  required DateTime now,
});

List<NumericPoint> downsampleTrend(
  List<NumericPoint> raw, {
  required int pixelWidth,
});
```

- [ ] **Step 1：写范围、聚合和降采样的失败测试**

```dart
test('30 天包含今天和前 29 个本地自然日', () {
  final bounds = boundsForRange(HistoryRange.days30, DateTime(2026, 9, 8, 23, 30));
  expect(bounds.startInclusive, DateTime(2026, 8, 10));
  expect(bounds.endExclusive, DateTime(2026, 9, 9));
});

test('月桶补足 12 个月，平均间隔按本地自然日', () {
  final result = buildRecordStatistics(
    type: RecordType.bath,
    records: presentationsAt(<DateTime>[
      DateTime(2026, 7, 31, 23, 59),
      DateTime(2026, 8, 1, 0, 1),
    ]),
    now: DateTime(2026, 9, 8),
  ) as FrequencyStatistics;

  expect(result.months, hasLength(12));
  expect(result.months.where((MonthCount month) => month.count == 0), isNotEmpty);
  expect(result.averageIntervalDays, 1);
});

test('降采样保留首尾与局部极值', () {
  final points = pointsWithSpike(count: 100, spikeIndex: 50, spike: 9);
  final sampled = downsampleTrend(points, pixelWidth: 10);
  expect(sampled.first, points.first);
  expect(sampled.last, points.last);
  expect(sampled.any((NumericPoint point) => point.value == 9), isTrue);
});
```

- [ ] **Step 2：运行测试，确认类型不存在**

Run: `flutter test test/data/record_statistics_test.dart`

Expected: FAIL，错误包含 `Undefined name 'boundsForRange'`。

- [ ] **Step 3：实现不可变值类型与范围**

30/90 天边界分别是本地今天减 29/89 天到明日零点；`all` 两端为 null。所有集合使用不可变 List。`NumericPoint` 保存 `recordId`、本地 `occurredAt`、`value`。

- [ ] **Step 4：实现穷尽统计策略**

```dart
return switch (type) {
  RecordType.weight || RecordType.temperature => _numeric(type, records),
  RecordType.vaccine => _categorical(records, now, categoryKey: '疫苗种类', fallback: '其他'),
  RecordType.anomaly => _categorical(records, now, categoryKey: '异常类型', fallback: '未分类'),
  RecordType.diary => _categorical(records, now, categoryKey: '心情', fallback: '未标记'),
  _ => _frequency(records, now),
};
```

连续数值保留每条有效记录和同日多点；分布按数量降序、标签升序。平均间隔按相邻本地年月日的天数差求算术平均，少于两条为 null。

- [ ] **Step 5：实现仅用于绘制的 min/max bucket 降采样**

`raw.length <= pixelWidth * 2` 时返回不可变原列表；否则每桶保留局部最小与最大并按原始下标排序，始终保留首尾，以 `recordId` 去重。tooltip 与统计不得调用此结果。

- [ ] **Step 6：运行测试和 analyzer**

Run:

```bash
flutter test test/data/record_statistics_test.dart
flutter analyze
```

Expected: PASS；analyzer 无问题。

- [ ] **Step 7：提交**

```bash
git add lib/data/models/history_range.dart lib/data/models/record_statistics.dart test/data/record_statistics_test.dart
git commit -m "feat: add record history statistics"
```

## Task 4：真正的 512×512 头像裁剪处理器

**Files:**

- Modify: `lib/data/photo/photo_store_api.dart:23-32`
- Create: `lib/features/cat/avatar_image_processor.dart`
- Create: `test/features/avatar_image_processor_test.dart`
- Modify: `test/data/photo_store_test.dart`

**Interfaces:**

```dart
class PhotoDecodeException implements Exception {
  const PhotoDecodeException();
}

@immutable
class AvatarSource {
  const AvatarSource({required this.image});
  final img.Image image; // 已 bake EXIF orientation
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

AvatarSource prepareAvatarSource(PendingPhoto source);

AvatarCropRect sourceCropRect({
  required Size sourceSize,
  required double cropExtent,
  required double totalScale,
  required Offset imageCenterOffset,
});

PendingPhoto renderAvatarCrop({
  required AvatarSource source,
  required AvatarCropRect crop,
});
```

- [ ] **Step 1：写解码错误、坐标 clamp 和输出尺寸的失败测试**

```dart
test('输出是真正的 512x512 JPEG', () {
  final PendingPhoto input = PendingPhoto(
    sourceName: 'wide.png',
    bytes: Uint8List.fromList(img.encodePng(img.Image(width: 900, height: 400))),
  );
  final AvatarSource source = prepareAvatarSource(input);
  final PendingPhoto output = renderAvatarCrop(
    source: source,
    crop: const AvatarCropRect(x: 250, y: 0, size: 400),
  );

  final img.Image decoded = img.decodeJpg(output.bytes)!;
  expect((decoded.width, decoded.height), (512, 512));
});

test('非法图片抛稳定 PhotoDecodeException', () {
  expect(
    () => prepareAvatarSource(
      PendingPhoto(sourceName: 'bad.bin', bytes: Uint8List.fromList(<int>[1, 2, 3])),
    ),
    throwsA(isA<PhotoDecodeException>()),
  );
});
```

另测 `sourceCropRect` 在四个极端平移下不会越界，且 crop size 至少为 1。

- [ ] **Step 2：运行测试，确认处理器不存在**

Run: `flutter test test/features/avatar_image_processor_test.dart`

Expected: FAIL，错误包含目标文件或 `AvatarSource` 不存在。

- [ ] **Step 3：实现稳定图片解码与 EXIF 校正**

```dart
img.Image _decode(Uint8List bytes) {
  final img.Image? decoded = img.decodeImage(bytes);
  if (decoded == null) throw const PhotoDecodeException();
  return img.bakeOrientation(decoded);
}
```

同时将 `compressPhotoBytes` 的 `decodeImage(source)!` 改为上述稳定异常语义；普通照片仍最长边 1600、JPEG quality 85。

- [ ] **Step 4：实现裁剪坐标和输出**

交互约定的 `totalScale` 是源像素到屏幕像素比例；`imageCenterOffset` 是图片中心相对裁剪框中心的屏幕偏移：

```dart
final int sourceSide = (cropExtent / totalScale).floor().clamp(1, min(width, height));
final double centerX = width / 2 - imageCenterOffset.dx / totalScale;
final double centerY = height / 2 - imageCenterOffset.dy / totalScale;
final int x = (centerX - sourceSide / 2).round().clamp(0, width - sourceSide);
final int y = (centerY - sourceSide / 2).round().clamp(0, height - sourceSide);
```

输出顺序固定为：`decodeImage → bakeOrientation → copyCrop → copyResize(width: 512, height: 512, interpolation: cubic) → encodeJpg(quality: 90)`。返回内存 `PendingPhoto(sourceName: 'avatar.jpg', ...)`，不创建临时正式文件。

- [ ] **Step 5：运行图片与 PhotoStore 测试**

Run:

```bash
flutter test test/features/avatar_image_processor_test.dart
flutter test test/data/photo_store_test.dart
flutter analyze
```

Expected: PASS；现有普通照片 1600 限制不回归。

- [ ] **Step 6：提交**

```bash
git add lib/data/photo/photo_store_api.dart lib/features/cat/avatar_image_processor.dart test/features/avatar_image_processor_test.dart test/data/photo_store_test.dart
git commit -m "feat: add 512 pixel avatar crop processor"
```

## Task 5：CatDraft、资料更新与响应式单猫读取

**Files:**

- Create: `lib/data/models/cat_draft.dart`
- Modify: `lib/data/repositories/cat_repository.dart:36-139`
- Create: `test/data/cat_draft_test.dart`
- Modify: `test/data/cat_repository_test.dart`

**Interfaces:**

```dart
sealed class CatAvatarChange {
  const CatAvatarChange();
}
final class KeepCatAvatar extends CatAvatarChange { const KeepCatAvatar(); }
final class RemoveCatAvatar extends CatAvatarChange { const RemoveCatAvatar(); }
final class ReplaceCatAvatar extends CatAvatarChange {
  const ReplaceCatAvatar(this.photo);
  final PendingPhoto photo;
}

@immutable
class CatDraft {
  const CatDraft({
    required this.name,
    required this.gender,
    required this.isNeutered,
    required this.themeColorIndex,
    this.birthday,
    this.breed,
    this.adoptedAt,
    this.avatarChange = const KeepCatAvatar(),
  });

  factory CatDraft.empty();
  factory CatDraft.fromCat(Cat cat);
  CatDraft normalized();
  CatDraftValidation validate(DateTime today);
  CatDraft copyWith({...});
}

@immutable
class CatDraftValidation {
  const CatDraftValidation(this.errors);
  final Map<String, String> errors;
  bool get isValid => errors.isEmpty;
}
```

Repository 新接口：

```dart
class CatNotFoundException implements Exception {
  const CatNotFoundException(this.catId);
  final String catId;
}

Stream<Cat?> watchById(String id);

Future<Cat> update({
  required String id,
  required String name,
  required Gender gender,
  required bool isNeutered,
  required int themeColorIndex,
  required String? avatarPath,
  DateTime? birthday,
  String? breed,
  DateTime? adoptedAt,
});

Future<Set<String>> referencedAvatarPaths();
```

- [ ] **Step 1：写规范化与日期校验失败测试**

```dart
test('规范化名字和品种，并拒绝领养日早于生日', () {
  final CatDraft draft = CatDraft.empty().copyWith(
    name: '  咕噜  ',
    breed: '   ',
    birthday: DateTime(2024, 2, 1),
    adoptedAt: DateTime(2024, 1, 31),
  );

  expect(draft.normalized().name, '咕噜');
  expect(draft.normalized().breed, isNull);
  expect(draft.validate(DateTime(2026, 9, 8)).errors['adoptedAt'], isNotNull);
});
```

补：空名、未来生日、未来领养日、主题索引 -1/6、合法完整资料。

- [ ] **Step 2：运行失败测试**

Run: `flutter test test/data/cat_draft_test.dart`

Expected: FAIL，`CatDraft` 不存在。

- [ ] **Step 3：实现草稿和值校验**

稳定错误 key 为 `name`、`birthday`、`adoptedAt`、`themeColorIndex`。日期比较先归一到本地 `DateTime(year, month, day)`；品种 trim 后空字符串变 null；名字 trim 后为空时错误为“请输入猫咪名字”。主题索引限制在 `0 <= index < catThemePalette.length`，模型通过构造参数接收 `themeColorCount` 或固定由调用方校验为 6，避免 data 层导入 theme。

- [ ] **Step 4：写 Repository 响应流和字段更新失败测试**

```dart
test('update 只更新资料字段并推动 watchById', () async {
  final Future<Cat?> next = repository.watchById(cat.id).firstWhere(
    (Cat? value) => value?.name == '黑炭',
  );

  await repository.update(
    id: cat.id,
    name: '黑炭',
    gender: Gender.male,
    isNeutered: true,
    themeColorIndex: 2,
    avatarPath: 'photos/avatar.jpg',
    birthday: DateTime(2024, 1, 1),
    breed: '中华田园猫',
    adoptedAt: DateTime(2024, 3, 1),
  );

  expect((await next)!.avatarPath, 'photos/avatar.jpg');
});
```

- [ ] **Step 5：实现字段级更新与头像引用**

使用 `CatsCompanion` 明确设置所有可编辑字段和 `updatedAt`；where 同时过滤 `id` 与 `deletedAt.isNull()`。若更新行数不是 1，抛 `CatNotFoundException(id)`。保留旧 `updateCat` 只给现有调用方过渡，后续无调用后删除。

- [ ] **Step 6：运行测试与 analyzer**

Run:

```bash
flutter test test/data/cat_draft_test.dart
flutter test test/data/cat_repository_test.dart
flutter analyze
```

Expected: PASS。

- [ ] **Step 7：提交**

```bash
git add lib/data/models/cat_draft.dart lib/data/repositories/cat_repository.dart test/data/cat_draft_test.dart test/data/cat_repository_test.dart
git commit -m "feat: add cat profile draft and updates"
```

## Task 6：资料生命周期、级联删除与孤儿清理

**Files:**

- Modify: `lib/data/repositories/cat_repository.dart`
- Create: `lib/data/services/cat_profile_service.dart`
- Modify: `lib/data/providers.dart:20-50`
- Modify: `lib/main.dart:18-27`
- Create: `test/data/cat_profile_service_test.dart`

**Interfaces:**

```dart
@immutable
class CatDeletionPreview {
  const CatDeletionPreview({required this.recordCount});
  final int recordCount;
}

@immutable
class DeletedCatData {
  const DeletedCatData({
    required this.cat,
    required this.recordCount,
    required this.photoPaths,
  });
  final Cat cat;
  final int recordCount;
  final Set<String> photoPaths;
}

Future<CatDeletionPreview> deletionPreview(String catId);
Future<DeletedCatData> softDeleteCascade(String catId);

class CatProfileException implements Exception {
  const CatProfileException(this.cause, this.stackTrace);
  final Object cause;
  final StackTrace stackTrace;
}

class CatProfileService {
  const CatProfileService(this._cats, this._records, this._photos);
  Future<Cat> create(CatDraft draft, {required DateTime today});
  Future<Cat> update(String catId, CatDraft draft, {required DateTime today});
  Future<CatDeletionPreview> deletionPreview(String catId);
  Future<DeletedCatData> delete(String catId);
  Future<void> cleanOrphans();
}
```

- [ ] **Step 1：写头像替换与数据库失败补偿测试**

使用可记录 `commit/delete/cleanOrphans` 调用的 FakePhotoStore，以及可强制失败的 Repository seam。

```dart
test('更新数据库失败时删除新头像并保留旧头像', () async {
  photos.files['photos/old.jpg'] = bytes;
  cats.failNextUpdate = true;
  final CatDraft draft = CatDraft.fromCat(cat).copyWith(
    avatarChange: ReplaceCatAvatar(newAvatar),
  );

  await expectLater(
    service.update(cat.id, draft, today: fixedToday),
    throwsA(isA<CatProfileException>()),
  );

  expect(photos.deleted, contains('photos/new.jpg'));
  expect(photos.deleted, isNot(contains('photos/old.jpg')));
});
```

补：创建成功、创建 DB 失败删新图、替换成功删旧图、移除成功删旧图、旧图删除失败不把成功保存改判为失败。

- [ ] **Step 2：运行测试确认服务不存在**

Run: `flutter test test/data/cat_profile_service_test.dart`

Expected: FAIL，`CatProfileService` 不存在。

- [ ] **Step 3：实现 create/update 补偿顺序**

顺序固定：校验规范化草稿 → 如替换则 `PhotoStore.commit([photo])` → Repository 写入 → DB 失败删除本次新路径 → DB 成功后 best-effort 删除旧路径。`KeepCatAvatar` 更新时读取原 Cat 并保留路径；`RemoveCatAvatar` 写 null。

- [ ] **Step 4：写四表事务回滚与删除资产测试**

```dart
test('任一关联表更新失败时四表均回滚且不删文件', () async {
  await db.customStatement('''
    CREATE TRIGGER fail_tile_delete
    BEFORE UPDATE OF deleted_at ON tiles
    BEGIN SELECT RAISE(ABORT, 'forced failure'); END
  ''');

  await expectLater(service.delete(catId), throwsA(anything));

  expect(await cats.getById(catId), isNotNull);
  expect(await records.watchTimeline(catId).first, isNotEmpty);
  expect(await tiles.watchForCat(catId).first, isNotEmpty);
  expect(await reminders.watchAllForCat(catId).first, isNotEmpty);
  expect(photos.deleted, isEmpty);
});
```

另测确认框计数只统计未删除记录；真正删除在事务内重新读取头像和未删除记录照片；一个文件删除失败仍继续删除其余文件。

- [ ] **Step 5：实现删除预览和四表事务**

`deletionPreview` 用 `records.id.count()`；`softDeleteCascade` 在 `_db.transaction` 内：重新读取存活猫和记录 → 用 `ParsedRecordPayload` 收集图片 → 用同一 `ts` 更新 `cats/records/tiles/reminderRules` 的 `deletedAt` 和 `updatedAt` → 返回不可变 `DeletedCatData`。不存在时抛 `CatNotFoundException`。

- [ ] **Step 6：实现删除后文件清理和启动孤儿清理**

`CatProfileService.delete` 先等待 DB 事务成功，再逐路径独立 try/catch 调用 `PhotoStore.delete`。`cleanOrphans` 合并：

```dart
final Set<String> referenced = <String>{
  ...await _cats.referencedAvatarPaths(),
  ...await _records.referencedPhotoPaths(),
};
await _photos.cleanOrphans(referenced);
```

`main.dart` 改为调用 `catProfileServiceProvider.cleanOrphans()`，异常继续不阻塞启动。

- [ ] **Step 7：增加 provider**

```dart
final Provider<CatProfileService> catProfileServiceProvider =
    Provider<CatProfileService>((Ref ref) => CatProfileService(
      ref.watch(catRepositoryProvider),
      ref.watch(recordRepositoryProvider),
      ref.watch(photoStoreProvider),
    ));
```

- [ ] **Step 8：运行定向测试和 analyzer**

Run:

```bash
flutter test test/data/cat_profile_service_test.dart
flutter test test/data/cat_repository_test.dart test/data/history_repository_test.dart
flutter analyze
```

Expected: PASS。

- [ ] **Step 9：提交**

```bash
git add lib/data/repositories/cat_repository.dart lib/data/services/cat_profile_service.dart lib/data/providers.dart lib/main.dart test/data/cat_profile_service_test.dart
git commit -m "feat: add cat profile lifecycle service"
```

## Task 7：稳定参数、增长窗口与统计 providers

**Files:**

- Modify: `lib/data/providers.dart`
- Create: `lib/features/cat/cat_profile_providers.dart`
- Create: `lib/features/detail/record_type_detail_provider.dart`
- Create: `test/data/history_window_provider_test.dart`

**Interfaces:**

```dart
final catProvider = StreamProvider.family<Cat?, String>(...);
final storedPhotoBytesProvider = FutureProvider.family<Uint8List?, String>(...);

typedef WeightHistoryKey = ({String catId, HistoryRange range});
typedef RecordTypeDetailKey = ({String catId, RecordType type});

final catTimelineLimitProvider =
    NotifierProvider.family<HistoryLimitController, int, String>(
  HistoryLimitController.new,
);

final recordTypeHistoryLimitProvider =
    NotifierProvider.family<HistoryLimitController, int, RecordTypeDetailKey>(
  HistoryLimitController.new,
);

final recordTypeRangeProvider =
    NotifierProvider.family<RecordTypeRangeController, HistoryRange, RecordTypeDetailKey>(
  RecordTypeRangeController.new,
);

@immutable
class HistoryWindow {
  const HistoryWindow({
    required this.items,
    required this.hasMore,
    required this.autoLoadEnabled,
  });
  final List<RecordPresentation> items;
  final bool hasMore;
  final bool autoLoadEnabled;
}

const int kHistoryPageSize = 40;
const int kHistoryAutoLimit = 1000;
```

- [ ] **Step 1：写窗口增长、hasMore 和 1000 上限测试**

```dart
test('到 1000 后自动增长停止，显式请求仍增长', () {
  final ProviderContainer container = ProviderContainer();
  addTearDown(container.dispose);
  final notifier = container.read(catTimelineLimitProvider(catId).notifier);

  for (int i = 0; i < 30; i++) notifier.loadMore();
  expect(container.read(catTimelineLimitProvider(catId)), 1000);

  notifier.loadMore();
  expect(container.read(catTimelineLimitProvider(catId)), 1000);
  notifier.loadMore(explicit: true);
  expect(container.read(catTimelineLimitProvider(catId)), 1040);
});
```

另测 Repository 查询 `limit + 1` 时 `items.length == limit` 且 `hasMore == true`，未知类型不会进入 items。

- [ ] **Step 2：运行失败测试**

Run: `flutter test test/data/history_window_provider_test.dart`

Expected: FAIL，目标 provider 不存在。

- [ ] **Step 3：实现基础参数 providers**

```dart
final catProvider = StreamProvider.family<Cat?, String>(
  (Ref ref, String catId) => ref.watch(catRepositoryProvider).watchById(catId),
);

final storedPhotoBytesProvider = FutureProvider.family<Uint8List?, String>(
  (Ref ref, String path) => ref.watch(photoStoreProvider).readBytes(path),
);
```

- [ ] **Step 4：实现窗口控制器与数据 provider**

定义 `HistoryLimitController<Key> extends FamilyNotifier<int, Key>`：`build(Key key) => 40`，`loadMore({bool explicit = false})` 在 1000 以下增长 40，达到 1000 后仅 explicit 才继续。`RecordTypeRangeController` 默认返回 `HistoryRange.days90`，提供 `select(HistoryRange range)`。实现时若 Riverpod 3 的生成签名与上述手写泛型不兼容，使用两个薄的 family notifier，但 provider 公共名称和状态类型必须保持不变。

查询传 `limit + 1`，先将 `CatRecord` 转 `RecordPresentation?`，过滤 null，按记录 id 去重，再取前 limit。注意 SQL 已过滤未知类型，因此不会因转换 null 误判 `hasMore`。

- [ ] **Step 5：实现体重与单类型统计 providers**

`weightHistoryProvider(WeightHistoryKey)` 计算 `boundsForRange` 后调用 `watchRange`；单类型连续数值统计读取 `recordTypeRangeProvider(key)`，默认 90 天并支持 30 天/90 天/全部切换；频次与分布始终取最近 12 个自然月边界。

- [ ] **Step 6：运行测试和 analyzer**

Run:

```bash
flutter test test/data/history_window_provider_test.dart
flutter test test/data/record_statistics_test.dart
flutter analyze
```

Expected: PASS。

- [ ] **Step 7：提交**

```bash
git add lib/data/providers.dart lib/features/cat/cat_profile_providers.dart lib/features/detail/record_type_detail_provider.dart test/data/history_window_provider_test.dart
git commit -m "feat: add reactive history window providers"
```

## Task 8：go_router 导航骨架

**Files:**

- Modify: `pubspec.yaml:9-24`
- Modify: `pubspec.lock`
- Create: `lib/app/app_router.dart`
- Modify: `lib/app/app.dart`
- Create: `test/app/app_router_test.dart`

- [ ] **Step 1：固定添加依赖并获取 lockfile**

在 dependencies 加：

```yaml
go_router: 18.0.1
```

Run: `flutter pub get`

Expected: exit 0，`pubspec.lock` 固定解析版本。

- [ ] **Step 2：先写无效路径和未知记录类型测试**

先创建三个目标页面的明确空状态骨架（`CatEditorPage` 显示“新建猫咪”或“编辑猫咪”，`CatProfilePage` 显示“档案加载中”，`RecordTypeDetailPage` 显示“<类型>历史”），再写路由测试；路由文件必须暴露 `routerProvider` 和 `RouteProblemPage`。

```dart
testWidgets('未知 recordType 显示可恢复错误', (WidgetTester tester) async {
  await tester.pumpWidget(routerHarness());
  container.read(routerProvider).go('/cats/cat-1/records/not-real');
  await tester.pump();

  expect(find.text('无法识别这类记录'), findsOneWidget);
  expect(find.text('返回首页'), findsOneWidget);
});
```

- [ ] **Step 3：运行测试，确认 routerProvider 不存在**

Run: `flutter test test/app/app_router_test.dart`

Expected: FAIL，`routerProvider` 不存在。

- [ ] **Step 4：建立公共路径与错误页**

```dart
final Provider<GoRouter> routerProvider = Provider<GoRouter>((Ref ref) {
  final GoRouter router = GoRouter(
    initialLocation: '/',
    routes: <RouteBase>[
      GoRoute(path: '/', builder: (_, _) => const HomePage()),
      GoRoute(path: '/cats/new', builder: (_, _) => const CatEditorPage(catId: null)),
      GoRoute(
        path: '/cats/:catId',
        builder: (_, GoRouterState state) =>
            CatProfilePage(catId: state.pathParameters['catId']!),
      ),
      GoRoute(
        path: '/cats/:catId/edit',
        builder: (_, GoRouterState state) =>
            CatEditorPage(catId: state.pathParameters['catId']!),
      ),
      GoRoute(
        path: '/cats/:catId/records/:recordType',
        builder: (_, GoRouterState state) {
          final RecordType? type = RecordType.fromStorageKey(
            state.pathParameters['recordType']!,
          );
          return type == null
              ? const RouteProblemPage(message: '无法识别这类记录')
              : RecordTypeDetailPage(
                  catId: state.pathParameters['catId']!,
                  type: type,
                );
        },
      ),
    ],
    errorBuilder: (_, GoRouterState state) =>
        RouteProblemPage(message: state.error?.toString() ?? '页面不存在'),
  );
  ref.onDispose(router.dispose);
  return router;
});
```

本任务创建三个页面文件并实现明确空状态骨架：`CatEditorPage` 显示标题，`CatProfilePage` 显示“档案加载中”，`RecordTypeDetailPage` 显示“<类型>历史”。Tasks 9–11 在同一文件中替换正文，不重复创建文件。

- [ ] **Step 5：迁移 CatApp**

将 `CatApp` 改为 `ConsumerWidget`，保留主题：

```dart
return MaterialApp.router(
  routerConfig: ref.watch(routerProvider),
  title: '猫咪档案',
  debugShowCheckedModeBanner: false,
  theme: buildAppTheme(...),
  darkTheme: buildAppTheme(...),
);
```

公共页面用 `context.push` 保留返回栈；创建/编辑完成和删除后用 `context.go` 到确定位置。头像裁剪因为携带内存字节，后续继续用 `MaterialPageRoute<PendingPhoto>`；`RecordSheet` 继续底部弹层。

- [ ] **Step 6：运行路由测试和现有首页测试**

Run:

```bash
flutter test test/app/app_router_test.dart
flutter test test/features/home_page_test.dart
flutter analyze
```

Expected: PASS。

- [ ] **Step 7：提交**

```bash
git add pubspec.yaml pubspec.lock lib/app/app_router.dart lib/app/app.dart lib/features/cat/cat_editor_page.dart lib/features/cat/cat_profile_page.dart lib/features/detail/record_type_detail_page.dart test/app/app_router_test.dart
git commit -m "feat: add cat profile routes"
```

## Task 9：头像裁剪页、编辑 Controller 与表单页

**Files:**

- Create: `lib/features/cat/avatar_crop_page.dart`
- Create: `lib/features/cat/cat_editor_controller.dart`
- Modify: `lib/features/cat/cat_editor_page.dart`
- Create: `test/features/avatar_crop_page_test.dart`
- Create: `test/features/cat_editor_page_test.dart`

**Controller:**

```dart
@immutable
class CatEditorState {
  const CatEditorState({required this.draft, required this.isSaving, this.saveError});
  final CatDraft draft;
  final bool isSaving;
  final Object? saveError;
}

class CatEditorController extends AsyncNotifier<CatEditorState> {
  CatEditorController(this.catId);
  final String? catId;
  @override
  Future<CatEditorState> build();
  void replaceDraft(CatDraft draft);
  Future<Cat?> save({required DateTime today});
}
```

- [ ] **Step 1：写裁剪缩放边界和取消/确认测试**

测试用固定 900×400 PNG，裁剪框 300。手势把图片拖到极限后，通过暴露给测试的 `AvatarCropViewport` 值断言 offset 已 clamp；滚轮缩放不超过 6；取消返回 null；确认返回可解码 512×512 JPEG。

- [ ] **Step 2：运行裁剪页测试确认失败**

Run: `flutter test test/features/avatar_crop_page_test.dart`

Expected: FAIL，`AvatarCropPage` 不存在。

- [ ] **Step 3：实现触摸和桌面裁剪交互**

`coverScale = max(cropExtent / imageWidth, cropExtent / imageHeight)`；`userZoom` 限制 `[1, 6]`。`GestureDetector.onScaleStart/onScaleUpdate` 处理双指缩放和拖动，`Listener.onPointerSignal` 处理 `PointerScrollEvent`。每次更新 clamp：

```dart
final double displayedWidth = source.width * coverScale * userZoom;
final double maxDx = displayedWidth / 2 - cropExtent / 2;
offset = Offset(
  offset.dx.clamp(-maxDx, maxDx),
  offset.dy.clamp(-maxDy, maxDy),
);
```

确认时用 Task 4 的 `sourceCropRect` 和 `renderAvatarCrop`；圆形只用于遮罩预览，输出仍是正方形 JPEG。

- [ ] **Step 4：写 Controller 防重复保存与失败保留草稿测试**

```dart
test('保存中第二次调用不触发第二次创建', () async {
  final Future<Cat?> first = controller.save(today: fixedToday);
  final Future<Cat?> second = controller.save(today: fixedToday);
  expect(await second, isNull);
  expect(fakeService.createCalls, 1);
  fakeService.completeCreate(cat);
  expect(await first, cat);
});
```

- [ ] **Step 5：实现 Controller 和完整表单**

编辑时从 `catProvider(catId)` 或 Repository 读取并初始化 `CatDraft.fromCat`；新建用 `CatDraft.empty()`。字段包含头像、名字、生日、性别、品种、绝育、领养日、六色主题。日期选择上限今天；保存前仍调用模型校验。头像选择来源：相册和支持平台的相机；选择后临时 push `AvatarCropPage`，确认结果写 `ReplaceCatAvatar`；移除写 `RemoveCatAvatar`。

保存成功：新建先 `selectedCatIdProvider.select(cat.id)` 再 `context.go('/cats/${Uri.encodeComponent(cat.id)}')`；编辑 `context.go` 回档案。失败显示页面内错误，草稿不清空。删除入口本任务只渲染，Task 13 接完整流程。

- [ ] **Step 6：写并运行 Widget 测试**

覆盖：只有名字必填、未来日期错误、完整资料映射、保存中禁用、失败保留字段、头像裁剪结果进入草稿、编辑加载不存在猫时显示可返回首页错误。

Run:

```bash
flutter test test/features/avatar_crop_page_test.dart
flutter test test/features/cat_editor_page_test.dart
flutter analyze
```

Expected: PASS。

- [ ] **Step 7：提交**

```bash
git add lib/features/cat/avatar_crop_page.dart lib/features/cat/cat_editor_controller.dart lib/features/cat/cat_editor_page.dart test/features/avatar_crop_page_test.dart test/features/cat_editor_page_test.dart
git commit -m "feat: add cat editor and avatar crop"
```

## Task 10：档案页、记录时间线和体重图

**Files:**

- Modify: `lib/features/cat/cat_profile_page.dart`
- Create: `lib/features/cat/widgets/stored_photo.dart`
- Create: `lib/features/cat/widgets/record_timeline.dart`
- Create: `lib/features/cat/widgets/weight_chart.dart`
- Create: `test/features/cat_profile_page_test.dart`
- Create: `test/features/weight_chart_test.dart`

- [ ] **Step 1：写档案状态和时间线分组失败测试**

覆盖 loading 仍保留 AppBar、null/已删除猫可回首页、读取失败可重试、未填写资料行不显示、月份和日期降序分组、首次 40 条和接近底部增长到 80。

```dart
testWidgets('不存在的猫显示可返回首页状态', (WidgetTester tester) async {
  await tester.pumpWidget(profileHarness(catId: 'missing'));
  await tester.pump();
  expect(find.text('找不到这只猫咪'), findsOneWidget);
  expect(find.text('返回首页'), findsOneWidget);
});
```

- [ ] **Step 2：运行测试确认档案仍是占位页**

Run: `flutter test test/features/cat_profile_page_test.dart`

Expected: FAIL，找不到资料或时间线控件。

- [ ] **Step 3：实现局部照片读取和时间线**

`StoredPhoto(path:)` 监听 `storedPhotoBytesProvider(path)`：loading 显示局部色块，null/error 显示破图占位，成功使用 `Image.memory` 并限制 `cacheWidth`。不得把错误抛给父页面。

`RecordTimeline` 以本地年月日分组，输入输出保持降序；行展示类型、主摘要、时间、note 摘要和最多三图。`ScrollController.position.extentAfter < 300` 且 `autoLoadEnabled` 时调用 `loadMore()`；达到 1000 且 `hasMore` 时显示“继续加载”。点击行回调给 Task 11 的 `showRecordDetailSheet`。

- [ ] **Step 4：写体重空、单点、多点、范围和曲线边界测试**

```dart
testWidgets('同日两条体重均参与 30 天趋势', (WidgetTester tester) async {
  await pumpWeightCard(<NumericPoint>[
    point('a', DateTime(2026, 9, 8, 8), 4.1),
    point('b', DateTime(2026, 9, 8, 20), 4.2),
  ]);
  expect(find.bySemanticsLabel(contains('2 条体重记录')), findsOneWidget);
});
```

纯几何测试对每个 cubic 段采样 20 个 t，断言 y 始终位于相邻端点最小/最大之间；相同毫秒点不得除零；0 点显示录入 CTA，1 点不画趋势线。

- [ ] **Step 5：实现趋势几何和 painter**

采用受限单调三次 Hermite/Fritsch–Carlson 斜率；相同 x 点切为垂直 `lineTo`。绘制前调用 `downsampleTrend`，但吸附最近 x、tooltip 和摘要始终用原始点。`WeightChart` 接收不可变 `NumericStatistics`、accent 和 `onAddRecord`；`shouldRepaint` 比较模型、选中 id 和 progress。

点击或拖动按 x 距离吸附，显示本地日期、时间、重量。`MediaQuery.disableAnimationsOf(context)` 为真时 progress 直接为 1；否则仅首次数据出现时播放绘制动画。Semantics 文本包含记录数、最新、变化、最小和最大。

- [ ] **Step 6：实现档案页组合**

资料头展示头像、名字、年龄、品种和编辑按钮；摘要只显示有值字段；体重范围 segmented control 默认 90 天；0 点 CTA 复用 `showRecordSheet(catId, RecordType.weight)`。本任务同时创建 `record_detail_sheet.dart` 的完整公共函数签名和通用只读内容（发生时间、主摘要、details、note、照片列表）；Task 11 只增加原图 PageView 与单类型页面接线。

- [ ] **Step 7：运行测试和 analyzer**

Run:

```bash
flutter test test/features/weight_chart_test.dart
flutter test test/features/cat_profile_page_test.dart
flutter analyze
```

Expected: PASS。

- [ ] **Step 8：提交**

```bash
git add lib/features/cat/cat_profile_page.dart lib/features/cat/widgets/stored_photo.dart lib/features/cat/widgets/record_timeline.dart lib/features/cat/widgets/weight_chart.dart lib/features/detail/record_detail_sheet.dart test/features/cat_profile_page_test.dart test/features/weight_chart_test.dart
git commit -m "feat: add cat profile history and weight chart"
```

## Task 11：单类型详情、扩展统计和只读详情弹层

**Files:**

- Modify: `lib/features/detail/record_type_detail_provider.dart`
- Modify: `lib/features/detail/record_type_detail_page.dart`
- Modify: `lib/features/detail/record_detail_sheet.dart`
- Create: `lib/features/detail/widgets/statistics_panel.dart`
- Create: `test/features/record_type_detail_page_test.dart`
- Create: `test/features/record_detail_sheet_test.dart`

- [ ] **Step 1：写 16 类型策略、数据不足退化和新增入口测试**

```dart
test('16 种类型均返回已定义统计模型', () {
  for (final RecordType type in RecordType.values) {
    final RecordStatistics result = buildRecordStatistics(
      type: type,
      records: const <RecordPresentation>[],
      now: fixedNow,
    );
    expect(result, expectedStatisticsMatcher(type));
  }
});
```

Widget 测试断言：连续数值 0/1 点不显示空坐标系；频次少于两条不显示平均间隔；单类别显示文字和单值条而非饼图；顶部“新增记录”打开正确 `RecordSheet`。

- [ ] **Step 2：运行测试确认详情页仍是占位**

Run: `flutter test test/features/record_type_detail_page_test.dart`

Expected: FAIL，统计或历史控件不存在。

- [ ] **Step 3：实现 StatisticsPanel**

- `NumericStatistics`：复用 `WeightChart` 的通用趋势核心，标题和单位由 type.numeric 提供，支持 30/90/全部。
- `FrequencyStatistics`：最近 12 月柱条、最近一次、平均间隔；全零时只显示空态文字。
- `CategoricalStatistics`：月度频次 + 分类横向条；只有一类时显示单值条，不创建饼图。

所有图表有文字摘要，不靠颜色区分类别。

- [ ] **Step 4：实现单类型详情页**

页面监听 `catProvider(catId)`、`recordTypeStatisticsProvider(key)` 和历史窗口。顶部显示类型、最近记录和“新增记录”；新增调用：

```dart
await showRecordSheet(context, catId: catId, type: type);
```

不手工 refresh。历史使用 `RecordTimeline` 的单类型模式，继续 40 条增长窗口。

- [ ] **Step 5：扩展完整只读详情弹层**

```dart
Future<void> showRecordDetailSheet(
  BuildContext context, {
  required RecordPresentation record,
});
```

显示发生时间、主要值、`details` 全部条目、完整 note 和所有照片。照片独立监听 provider；点击缩略图打开 `PageView` 原图浏览。不得出现编辑或删除按钮。损坏 JSON 的记录仍可打开通用摘要。

- [ ] **Step 6：运行详情测试和 analyzer**

Run:

```bash
flutter test test/features/record_type_detail_page_test.dart
flutter test test/features/record_detail_sheet_test.dart
flutter test test/data/record_statistics_test.dart
flutter analyze
```

Expected: PASS。

- [ ] **Step 7：提交**

```bash
git add lib/features/detail/record_type_detail_provider.dart lib/features/detail/record_type_detail_page.dart lib/features/detail/record_detail_sheet.dart lib/features/detail/widgets/statistics_panel.dart test/features/record_type_detail_page_test.dart test/features/record_detail_sheet_test.dart
git commit -m "feat: add record type history details"
```

## Task 12：首页真实空态、头像条与磁贴历史入口

**Files:**

- Delete: `lib/data/seed_service.dart`
- Create: `test/helpers/seed_test_data.dart`
- Modify: `lib/features/home/home_page.dart:10-25,78-164,213-243`
- Modify: `lib/features/home/widgets/cat_switcher.dart`
- Modify: `lib/features/home/widgets/tile_card.dart:18-69,121-199`
- Modify: `lib/features/home/widgets/tile_grid.dart:23-34,288-304`
- Modify: `test/features/home_page_test.dart`
- Modify: `test/features/tile_card_test.dart`
- Modify: `test/features/tile_edit_mode_test.dart`

- [ ] **Step 1：把测试样例数据迁到 test helper**

将现有测试对 `SeedService.seedIfEmpty()` 的依赖替换为 `seedTestCatsAndRecords(AppDatabase db)`；helper 只能放在 `test/helpers`，生产代码不导入。

- [ ] **Step 2：写真空态和头像交互失败测试**

```dart
testWidgets('空数据库不会自动生成猫，按钮进入创建页', (WidgetTester tester) async {
  await pumpApp(tester, emptyDb);
  expect(find.text('还没有猫咪'), findsOneWidget);
  expect(await tester.runAsync(() => CatRepository(emptyDb).watchAll().first), isEmpty);

  await tester.tap(find.text('创建第一只猫'));
  await tester.pump();
  expect(find.text('新建猫咪'), findsOneWidget);
});
```

另测：单猫也显示头像；点非当前猫只切换；再次点当前头像进入档案；末尾“＋”进入新建；有效头像显示图片、失败回退首字。

- [ ] **Step 3：移除生产种子并接首页路由**

删除 `seedProvider`、`SeedService` import 和 `ref.watch(seedProvider)`。空态增加“创建第一只猫”按钮，`context.push('/cats/new')`。`CatSwitcher` 构造参数：

```dart
const CatSwitcher({required this.onOpenProfile, required this.onAddCat, super.key});
final ValueChanged<Cat> onOpenProfile;
final VoidCallback onAddCat;
```

当前头像点击调用 `onOpenProfile(cat)`；非当前头像只 select；末尾新增按钮调用 `onAddCat`。头像圆内用 `StoredPhoto`，失败由组件内部回退名字首字。

- [ ] **Step 4：写磁贴历史按钮不触发录入的失败测试**

```dart
await tester.tap(find.bySemanticsLabel('查看体重历史'));
await tester.pump();
expect(find.byType(RecordSheet), findsNothing);
expect(find.text('体重历史'), findsOneWidget);
```

另测编辑态不挂载历史按钮，卡片主体非编辑态仍即时打开 `RecordSheet`。

- [ ] **Step 5：实现历史回调和 44×44 次级按钮**

```dart
typedef TileHistoryOpener = void Function({
  required String catId,
  required RecordType type,
});
```

`TileGrid` 透传到 `TileCard`。非编辑态在卡片右上角渲染 `SizedBox.square(dimension: 44)` 的语义按钮，回调：

```dart
context.push(
  '/cats/${Uri.encodeComponent(catId)}/records/${type.storageKey}',
);
```

按钮作为 `Stack` 中位于 `CreamCard` 上方的子节点，使用 opaque 命中；点击只触发历史，不冒泡到卡片快速录入。编辑态完全不构建。

- [ ] **Step 6：运行首页与编辑态回归测试**

Run:

```bash
flutter test test/features/home_page_test.dart
flutter test test/features/tile_card_test.dart
flutter test test/features/tile_edit_mode_test.dart
flutter analyze
```

Expected: PASS。

- [ ] **Step 7：提交**

```bash
git add test/helpers/seed_test_data.dart lib/features/home/home_page.dart lib/features/home/widgets/cat_switcher.dart lib/features/home/widgets/tile_card.dart lib/features/home/widgets/tile_grid.dart test/features/home_page_test.dart test/features/tile_card_test.dart test/features/tile_edit_mode_test.dart
git rm lib/data/seed_service.dart
git commit -m "feat: connect cat profiles and history to home"
```

## Task 13：删除确认、相邻猫选择和编辑态退出

**Files:**

- Modify: `lib/data/providers.dart:56-76`
- Modify: `lib/features/cat/cat_editor_page.dart`
- Modify: `test/features/cat_editor_page_test.dart`
- Modify: `test/app/app_router_test.dart`
- Modify: `test/features/home_page_test.dart`

- [ ] **Step 1：写删除确认、事务失败和选择规则的失败测试**

覆盖：确认框显示未删除记录数；取消不删除；服务失败留在页面；删除中间当前猫选原排序下一只；删除末尾当前猫选上一只；删除非当前猫保持选择；删除最后一只清空选择并返回真实空态；成功始终退出磁贴编辑态。

```dart
testWidgets('删除最后一只猫后清空选择并返回空态', (WidgetTester tester) async {
  await openEditorForOnlyCat(tester);
  container.read(tileEditModeProvider.notifier).enter();
  await tester.tap(find.text('删除猫咪'));
  await tester.pump();
  expect(find.text('将同时删除 3 条记录'), findsOneWidget);
  await tester.tap(find.text('确认删除'));
  await pumpFixed(tester);

  expect(find.text('还没有猫咪'), findsOneWidget);
  expect(container.read(selectedCatIdProvider), isNull);
  expect(container.read(tileEditModeProvider), isFalse);
});
```

- [ ] **Step 2：运行测试，确认当前页面缺少删除确认框和状态处理**

Run: `flutter test test/features/cat_editor_page_test.dart`

Expected: FAIL，确认框或状态断言失败。

- [ ] **Step 3：增加明确清空 API**

```dart
class SelectedCatId extends Notifier<String?> {
  @override
  String? build() => null;
  void select(String id) => state = id;
  void clear() => state = null;
}
```

- [ ] **Step 4：实现确认与删除后选择算法**

确认前调用 `deletionPreview(catId)`。确认后快照当前已排序猫列表，再调用 service：

```dart
final List<Cat> before = ref.read(catsProvider).requireValue;
final String? selectedBefore = ref.read(selectedCatIdProvider);
final int deletedIndex = before.indexWhere((Cat cat) => cat.id == catId);
await ref.read(catProfileServiceProvider).delete(catId);
ref.read(tileEditModeProvider.notifier).exit();

final List<Cat> remaining = before.where((Cat cat) => cat.id != catId).toList();
if (selectedBefore == catId || selectedBefore == null && before.first.id == catId) {
  if (remaining.isEmpty) {
    ref.read(selectedCatIdProvider.notifier).clear();
  } else {
    final int nextIndex = deletedIndex.clamp(0, remaining.length - 1);
    ref.read(selectedCatIdProvider.notifier).select(remaining[nextIndex].id);
  }
}
if (context.mounted) context.go('/');
```

删除非当前猫时不改 selected id；`deletedIndex == remaining.length` 自然选择上一只。服务失败时不退出页面、不改选择、不退出编辑态，显示可重试错误。

- [ ] **Step 5：运行编辑、路由和首页测试**

Run:

```bash
flutter test test/features/cat_editor_page_test.dart
flutter test test/app/app_router_test.dart
flutter test test/features/home_page_test.dart
flutter analyze
```

Expected: PASS。

- [ ] **Step 6：提交**

```bash
git add lib/data/providers.dart lib/features/cat/cat_editor_page.dart test/features/cat_editor_page_test.dart test/app/app_router_test.dart test/features/home_page_test.dart
git commit -m "feat: complete cat deletion navigation"
```

## Task 14：无障碍、适配和全量验收

**Files:**

- Modify: affected files from Tasks 9–12 only when validation exposes a concrete issue
- Modify: corresponding focused tests

- [ ] **Step 1：增加无障碍和减弱动画测试**

断言：头像、“＋”、磁贴历史和图表触点有语义；点击区域至少 44×44；图表 Semantics 含最新/变化/最小/最大；大字体 2.0 下资料表单和历史行不溢出；`disableAnimations: true` 时趋势直接完成且无长期 ticker。

- [ ] **Step 2：运行全部测试**

Run: `flutter test`

Expected: exit 0，全部 PASS。失败时只修复根因并重跑对应测试，再重跑全量。

- [ ] **Step 3：运行静态分析**

Run: `flutter analyze`

Expected: `No issues found!`。

- [ ] **Step 4：构建三个目标**

Run:

```bash
flutter build windows --debug
flutter build web
flutter build apk --debug
```

Expected: 三个命令 exit 0。

- [ ] **Step 5：执行人工验收清单**

1. 全新库显示创建按钮，不出现“咕噜/黑炭”。
2. 创建猫后自动选中并进入档案，默认磁贴和提醒完整。
3. 单猫头像条仍显示；当前头像再次点击进档案；“＋”可新增。
4. 头像在触摸设备双指缩放，在桌面/Web 滚轮缩放，任何位置不露边。
5. 正式头像解码为 512×512 JPEG。
6. 替换、移除头像只在 DB 成功后删旧图；失败不丢旧图。
7. 体重 30/90/全部范围正确，同日多条都可选中。
8. 趋势曲线不越过相邻端点范围。
9. 时间线首次 40 条，滚动到 80/120，1000 后出现显式继续加载。
10. 16 类型详情采用正确统计；损坏 JSON 只影响单行。
11. 只读详情展示完整字段和全部照片，没有编辑/删除入口。
12. 磁贴主体继续快速录入；历史按钮只进入历史。
13. 删除当前猫按规则选择相邻猫；删空进入真实空态。
14. 删除事务失败时四表和文件保持原状。
15. 单文件删除失败不回滚 DB，下次孤儿清理回收。
16. 系统减弱动画时图表直接显示最终状态。

- [ ] **Step 6：检查工作区并提交验收修复（若有）**

Run: `git status --short`

Expected: `android/.kotlin/` 仍为未跟踪，未出现在 staged 列表。若 Step 1–5 没有产生代码修复，不创建空提交；若有修复，只暂存明确文件：

```bash
git add <本任务实际修复的明确文件>
git commit -m "fix: complete milestone 5 verification"
```

## 规格覆盖映射

| 规格 | 实施任务 |
|---|---|
| 路由与稳定参数 | Tasks 7–8 |
| 猫资料字段、校验、头像和保存补偿 | Tasks 4–6、9 |
| 真空态、头像条、新增和磁贴历史入口 | Task 12 |
| 档案头、资料摘要、体重图和全记录时间线 | Task 10 |
| 30/90/全部、同日多点、受控曲线和吸附 | Tasks 3、10 |
| 16 类型历史与扩展统计 | Tasks 3、7、11 |
| 损坏 JSON、未知类型和图片局部失败 | Tasks 1–2、10–11 |
| 删除预览、四表事务、相邻选择和文件清理 | Tasks 6、13 |
| 头像与记录照片孤儿引用并集 | Task 6 |
| 无障碍、44×44、大字体和减弱动画 | Tasks 10–12、14 |
| 全测试、analyze、三平台构建和 `.kotlin` 排除 | Task 14 |

## 实施风险锁定

- `PhotoStore.commit` 会再次执行普通 JPEG 编码；头像输入已经是 512×512，最长边不会变化，最终尺寸仍必须由测试验证。
- 裁剪必须先 `bakeOrientation` 再计算宽高，否则预览和输出错位。
- 删除确认计数和实际资产是两次读取；实际图片路径必须在删除事务内重读。
- `selectedCatProvider` 的 fallback 不会修正 `selectedCatIdProvider`；删除流程必须显式写选择。
- 增长窗口查询必须取 `limit + 1` 才能区分“恰好满页”和“仍有更多”。
- 同毫秒数值点拥有相同 x；曲线必须画垂直段，不能计算零分母斜率。
- 降采样只服务 painter；统计与 tooltip 始终使用原始点。
- `go_router` 公共页面可以深链；裁剪页因携带内存字节不能进入 URL。
- 不修改 `database.g.dart` 或 `schemaVersion`：本阶段没有表字段变化，也不做数据库迁移。

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/record_payload.dart';
import 'package:cat_app/data/models/record_presentation.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:flutter_test/flutter_test.dart';

CatRecord record({
  String id = 'record',
  String type = 'weight',
  double? numValue,
  String? textValue,
  String? extraJson,
  String? photoPaths,
}) => CatRecord(
  id: id,
  catId: 'cat',
  type: type,
  occurredAt: DateTime(2026, 9, 8, 14, 30).millisecondsSinceEpoch,
  createdAt: DateTime(2026, 9, 8, 15).millisecondsSinceEpoch,
  updatedAt: DateTime(2026, 9, 8, 15).millisecondsSinceEpoch,
  numValue: numValue,
  textValue: textValue,
  extraJson: extraJson,
  photoPaths: photoPaths,
);

void main() {
  test('所有 16 种已知类型均有独立可读摘要', () {
    for (final RecordType type in RecordType.values) {
      final RecordPresentation? result = RecordPresentation.fromRecord(
        record(type: type.storageKey, numValue: 4.15, textValue: '记录内容'),
      );
      expect(result, isNotNull, reason: type.storageKey);
      expect(result!.type, type);
      expect(result.primarySummary, isNotEmpty);
      expect(result.catId, 'cat');
      expect(result.recordId, 'record');
      expect(result.occurredAt, DateTime(2026, 9, 8, 14, 30));
      expect(result.createdAt, DateTime(2026, 9, 8, 15));
      expect(result.occurredAt.isUtc, isFalse);
    }
  });

  test('数值展示一位小数但统计保留原始精度', () {
    final RecordPresentation weight = RecordPresentation.fromRecord(
      record(numValue: 4.12345),
    )!;
    final RecordPresentation temperature = RecordPresentation.fromRecord(
      record(type: 'temperature', numValue: 38.56),
    )!;
    expect(weight.primarySummary, '4.1 kg');
    expect(weight.numericValue, 4.12345);
    expect(temperature.primarySummary, '38.6 ℃');
    expect(temperature.numericValue, 38.56);
  });

  test('缺失与非有限数值均退化为缺值摘要', () {
    for (final double? value in <double?>[
      null,
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      final RecordPresentation result = RecordPresentation.fromRecord(
        record(numValue: value),
      )!;
      expect(result.primarySummary, '未记录数值');
      expect(result.numericValue, isNull);
    }
  });

  test('文本选择记录与纯时间记录使用对应摘要', () {
    expect(
      RecordPresentation.fromRecord(
        record(type: 'foodChange', textValue: '  皇家  '),
      )!.primarySummary,
      '皇家',
    );
    expect(
      RecordPresentation.fromRecord(
        record(type: 'medication', textValue: '  '),
      )!.primarySummary,
      '已记录',
    );
    expect(
      RecordPresentation.fromRecord(record(type: 'bath'))!.primarySummary,
      '已完成',
    );
  });

  test('疫苗稳定 key 映射标签且未知值归入其他', () {
    expect(
      RecordPresentation.fromRecord(
        record(type: 'vaccine', extraJson: '{"vaccineKind":"trivalent"}'),
      )!.details['疫苗种类'],
      '猫三联',
    );
    for (final String payload in <String>[
      '{"vaccineKind":"future"}',
      '{"vaccineKind":2}',
      '[]',
      '{broken',
    ]) {
      final RecordPresentation result = RecordPresentation.fromRecord(
        record(type: 'vaccine', extraJson: payload),
      )!;
      expect(result.primarySummary, '其他');
      expect(result.details['疫苗种类'], '其他');
    }
  });

  test('异常记录保留分类与完整描述，未知分类可恢复', () {
    final RecordPresentation result = RecordPresentation.fromRecord(
      record(
        type: 'anomaly',
        extraJson: '{"anomalyKind":"vomiting"}',
        textValue: '早餐后吐了一次',
      ),
    )!;
    expect(result.primarySummary, '呕吐');
    expect(result.details['异常类型'], '呕吐');
    expect(result.details['描述'], '早餐后吐了一次');
    expect(
      RecordPresentation.fromRecord(
        record(type: 'anomaly', extraJson: '{"anomalyKind":"future"}'),
      )!.details['异常类型'],
      '未分类',
    );
  });

  test('损坏 JSON 仅降级当前日记并保留正文', () {
    final RecordPresentation result = RecordPresentation.fromRecord(
      record(
        type: 'diary',
        extraJson: '{broken',
        photoPaths: 'not-a-list',
        textValue: '正文仍可读',
      ),
    )!;
    expect(result.primarySummary, contains('正文仍可读'));
    expect(result.details['心情'], '未标记');
    expect(result.details['正文'], '正文仍可读');
    expect(result.photoPaths, isEmpty);
    expect(result.note, isNull);
  });

  test('日记心情映射标签且未知选项使用未标记', () {
    final RecordPresentation happy = RecordPresentation.fromRecord(
      record(type: 'diary', extraJson: '{"mood":"happy"}'),
    )!;
    expect(happy.primarySummary, '开心');
    expect(happy.details['心情'], '开心');
    expect(
      RecordPresentation.fromRecord(
        record(type: 'diary', extraJson: '{"mood":false}'),
      )!.details['心情'],
      '未标记',
    );
  });

  test('备注只接受去除首尾空白后的非空字符串', () {
    expect(
      RecordPresentation.fromRecord(
        record(extraJson: '{"note":"  已复查  "}'),
      )!.note,
      '已复查',
    );
    for (final String payload in <String>[
      '{"note":"   "}',
      '{"note":5}',
      '{"note":null}',
    ]) {
      expect(
        RecordPresentation.fromRecord(record(extraJson: payload))!.note,
        isNull,
      );
    }
  });

  test('载荷分别解析备注与照片，忽略非字符串和空路径', () {
    final ParsedRecordPayload parsed = ParsedRecordPayload.parse(
      record(
        extraJson: '{"note":"内容","nested":{"key":[1]}}',
        photoPaths: '[" photos/a.jpg ", 1, null, "", "photos/b.jpg"]',
      ),
    );
    expect(parsed.extra['note'], '内容');
    expect(parsed.photoPaths, <String>['photos/a.jpg', 'photos/b.jpg']);
    expect(() => parsed.extra['new'] = true, throwsUnsupportedError);
    expect(() => parsed.photoPaths.add('photos/c.jpg'), throwsUnsupportedError);
    expect(
      () => (parsed.extra['nested']! as Map<String, Object?>)['new'] = true,
      throwsUnsupportedError,
    );
  });

  test('一种载荷损坏不会丢失另一种有效载荷', () {
    final ParsedRecordPayload extraBroken = ParsedRecordPayload.parse(
      record(extraJson: '{broken', photoPaths: '["photos/a.jpg"]'),
    );
    final ParsedRecordPayload photosBroken = ParsedRecordPayload.parse(
      record(extraJson: '{"note":"保留"}', photoPaths: '{}'),
    );
    expect(extraBroken.extra, isEmpty);
    expect(extraBroken.photoPaths, <String>['photos/a.jpg']);
    expect(photosBroken.extra['note'], '保留');
    expect(photosBroken.photoPaths, isEmpty);
  });

  test('展示模型输出集合不可变', () {
    final RecordPresentation result = RecordPresentation.fromRecord(
      record(type: 'diary', textValue: '正文', photoPaths: '["photos/a.jpg"]'),
    )!;
    expect(() => result.details['new'] = 'value', throwsUnsupportedError);
    expect(() => result.photoPaths.add('photos/b.jpg'), throwsUnsupportedError);
  });

  test('未知类型返回 null 并发出局部诊断', () {
    final List<String> diagnostics = <String>[];
    expect(
      RecordPresentation.fromRecord(
        record(type: 'futureType'),
        onDiagnostic: diagnostics.add,
      ),
      isNull,
    );
    expect(diagnostics.single, contains('futureType'));
  });
}

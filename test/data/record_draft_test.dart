import 'dart:typed_data';

import 'package:cat_app/data/models/record_draft.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/data/models/record_validation.dart';
import 'package:cat_app/data/photo/photo_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final DateTime now = DateTime(2026, 9, 3, 12);

  test('数值型草稿使用安全默认值', () {
    expect(
      RecordDraft.initial(
        catId: 'cat',
        type: RecordType.weight,
        now: now,
      ).numValue,
      4.0,
    );
    expect(
      RecordDraft.initial(
        catId: 'cat',
        type: RecordType.temperature,
        now: now,
      ).numValue,
      38.5,
    );
  });

  test('copyWith 不修改原草稿且空白文本归一为 null', () {
    final RecordDraft original = RecordDraft.initial(
      catId: 'cat',
      type: RecordType.foodChange,
      now: now,
    );
    final RecordDraft updated = original.copyWith(textValue: '  皇家  ');
    final RecordDraft empty = updated.copyWith(textValue: '   ');

    expect(original.textValue, isNull);
    expect(updated.textValue, '皇家');
    expect(empty.textValue, isNull);
  });

  test('日记只有心情、正文或照片之一即可通过', () {
    final RecordDraft draft = RecordDraft.initial(
      catId: 'cat',
      type: RecordType.diary,
      now: now,
    ).copyWith(extra: <String, Object?>{'mood': 'happy'});

    expect(validateRecordDraft(draft, now).isValid, isTrue);
  });

  test('体重超出范围时返回稳定错误键', () {
    final RecordDraft draft = RecordDraft.initial(
      catId: 'cat',
      type: RecordType.weight,
      now: now,
    ).copyWith(numValue: 20);

    expect(
      validateRecordDraft(draft, now).errors['numValue'],
      '请输入 0.5–15.0 kg',
    );
  });

  test('未来时间和异常记录 other 描述分别被拒绝', () {
    final RecordDraft future = RecordDraft.initial(
      catId: 'cat',
      type: RecordType.bath,
      now: now,
    ).copyWith(occurredAt: now.add(const Duration(minutes: 1)));
    final RecordDraft anomaly = RecordDraft.initial(
      catId: 'cat',
      type: RecordType.anomaly,
      now: now,
    ).copyWith(extra: <String, Object?>{'anomalyKind': 'other'});

    expect(validateRecordDraft(future, now).errors['occurredAt'], isNotNull);
    expect(validateRecordDraft(anomaly, now).errors['textValue'], isNotNull);
  });

  test('疫苗、心情和异常选项使用稳定存储键', () {
    expect(RecordType.vaccine.options.map((RecordOption o) => o.key), <String>[
      'trivalent',
      'rabies',
      'quadrivalent',
      'other',
    ]);
    expect(RecordType.diary.moodOptions.map((RecordOption o) => o.key), <String>[
      'happy',
      'calm',
      'cuddly',
      'sleepy',
      'unwell',
    ]);
    expect(RecordType.anomaly.anomalyOptions.last.key, 'other');
  });

  test('照片数量限制为 6 张', () {
    final List<PendingPhoto> photos = <PendingPhoto>[
      for (int i = 0; i < 7; i++)
        PendingPhoto(sourceName: '$i.jpg', bytes: Uint8List.fromList(<int>[i])),
    ];
    final RecordDraft draft = RecordDraft.initial(
      catId: 'cat',
      type: RecordType.diary,
      now: now,
    ).copyWith(pendingPhotos: photos);

    expect(draft.pendingPhotos, hasLength(6));
  });
}

import 'dart:typed_data';

import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/cat_draft.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/data/photo/pending_photo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final DateTime today = DateTime(2026, 9, 8, 12);

  test('空草稿只要求名字，其余字段使用默认值', () {
    final CatDraft draft = CatDraft.empty();

    expect(draft.name, isEmpty);
    expect(draft.gender, Gender.unknown);
    expect(draft.isNeutered, isFalse);
    expect(draft.themeColorIndex, 0);
    expect(draft.avatarChange, isA<KeepCatAvatar>());
    expect(draft.validate(today).errors, <String, String>{'name': '请输入猫咪名字'});
    expect(draft.copyWith(name: '咕噜').validate(today).isValid, isTrue);
  });

  test('规范化名字、品种和日期，保留头像变更', () {
    final PendingPhoto photo = PendingPhoto(
      sourceName: 'avatar.jpg',
      bytes: Uint8List.fromList(<int>[1]),
    );
    final CatDraft draft = CatDraft.empty().copyWith(
      name: '  咕噜  ',
      breed: '  中华田园猫  ',
      birthday: DateTime(2024, 2, 1, 17, 45),
      adoptedAt: DateTime(2024, 3, 1, 9),
      avatarChange: ReplaceCatAvatar(photo),
    );

    final CatDraft normalized = draft.normalized();
    expect(normalized.name, '咕噜');
    expect(normalized.breed, '中华田园猫');
    expect(normalized.birthday, DateTime(2024, 2, 1));
    expect(normalized.adoptedAt, DateTime(2024, 3, 1));
    expect((normalized.avatarChange as ReplaceCatAvatar).photo, same(photo));
    expect(draft.name, '  咕噜  ');
    expect(draft.copyWith(breed: '   ').normalized().breed, isNull);
  });

  test('空白名字无效，校验结果不可修改', () {
    final CatDraftValidation validation = CatDraft.empty()
        .copyWith(name: ' \n\t ')
        .validate(today);

    expect(validation.errors['name'], '请输入猫咪名字');
    expect(() => validation.errors['name'] = 'changed', throwsUnsupportedError);
  });

  test('生日和领养日按本地自然日比较，今天晚些时候有效', () {
    final CatDraft draft = CatDraft.empty().copyWith(
      name: '咕噜',
      birthday: DateTime(2026, 9, 8, 23, 59),
      adoptedAt: DateTime(2026, 9, 8, 1),
    );

    expect(draft.validate(today).isValid, isTrue);
    expect(
      draft.copyWith(birthday: DateTime(2026, 9, 9)).validate(today).errors,
      contains('birthday'),
    );
    expect(
      draft.copyWith(adoptedAt: DateTime(2026, 9, 9)).validate(today).errors,
      contains('adoptedAt'),
    );
  });

  test('领养日不能早于生日，未填日期不限制另一日期', () {
    final CatDraft draft = CatDraft.empty().copyWith(
      name: '咕噜',
      birthday: DateTime(2024, 2, 1),
      adoptedAt: DateTime(2024, 1, 31),
    );

    expect(draft.validate(today).errors, contains('adoptedAt'));
    expect(draft.copyWith(birthday: null).validate(today).isValid, isTrue);
    expect(draft.copyWith(adoptedAt: null).validate(today).isValid, isTrue);
  });

  test('主题索引限制为六种颜色', () {
    final CatDraft draft = CatDraft.empty().copyWith(name: '咕噜');
    for (final int index in <int>[-1, 6]) {
      expect(
        draft.copyWith(themeColorIndex: index).validate(today).errors,
        contains('themeColorIndex'),
      );
    }
    for (int index = 0; index < 6; index++) {
      expect(
        draft.copyWith(themeColorIndex: index).validate(today).isValid,
        isTrue,
      );
    }
  });

  test('copyWith 区分未传入和清空可选资料', () {
    final CatDraft original = CatDraft.empty().copyWith(
      name: '咕噜',
      birthday: DateTime(2024, 1, 1),
      breed: '中华田园猫',
      adoptedAt: DateTime(2024, 2, 1),
      gender: Gender.female,
      isNeutered: true,
      themeColorIndex: 5,
      avatarChange: const RemoveCatAvatar(),
    );

    final CatDraft unchanged = original.copyWith();
    expect(unchanged.birthday, original.birthday);
    expect(unchanged.breed, original.breed);
    expect(unchanged.adoptedAt, original.adoptedAt);
    expect(unchanged.gender, Gender.female);
    expect(unchanged.isNeutered, isTrue);
    expect(unchanged.themeColorIndex, 5);
    expect(unchanged.avatarChange, same(original.avatarChange));

    final CatDraft cleared = original.copyWith(
      birthday: null,
      breed: null,
      adoptedAt: null,
    );
    expect(cleared.birthday, isNull);
    expect(cleared.breed, isNull);
    expect(cleared.adoptedAt, isNull);
    expect(original.breed, '中华田园猫');
  });

  test('从数据库猫建立草稿，默认保留原头像', () {
    final Cat cat = Cat(
      id: 'cat',
      name: '黑炭',
      avatarPath: 'photos/avatar.jpg',
      birthday: DateTime(2024, 1, 1).millisecondsSinceEpoch,
      gender: Gender.male,
      breed: '中华田园猫',
      isNeutered: true,
      adoptedAt: DateTime(2024, 2, 1).millisecondsSinceEpoch,
      themeColorIndex: 3,
      sortOrder: 5,
      createdAt: 100,
      updatedAt: 200,
    );

    final CatDraft draft = CatDraft.fromCat(cat);
    expect(draft.name, cat.name);
    expect(draft.gender, cat.gender);
    expect(draft.isNeutered, cat.isNeutered);
    expect(draft.themeColorIndex, cat.themeColorIndex);
    expect(draft.birthday, DateTime(2024, 1, 1));
    expect(draft.adoptedAt, DateTime(2024, 2, 1));
    expect(draft.breed, cat.breed);
    expect(draft.avatarChange, isA<KeepCatAvatar>());
    expect(draft.validate(today).isValid, isTrue);
  });
}

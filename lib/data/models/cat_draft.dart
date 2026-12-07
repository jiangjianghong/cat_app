import 'package:flutter/foundation.dart';

import '../db/database.dart';
import '../photo/pending_photo.dart';
import 'enums.dart';

const Object _unset = Object();

@immutable
sealed class CatAvatarChange {
  const CatAvatarChange();
}

final class KeepCatAvatar extends CatAvatarChange {
  const KeepCatAvatar();
}

final class RemoveCatAvatar extends CatAvatarChange {
  const RemoveCatAvatar();
}

final class ReplaceCatAvatar extends CatAvatarChange {
  const ReplaceCatAvatar(this.photo);

  final PendingPhoto photo;
}

/// Editable profile values. Avatar files are committed by CatProfileService.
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

  factory CatDraft.empty() => const CatDraft(
    name: '',
    gender: Gender.unknown,
    isNeutered: false,
    themeColorIndex: 0,
  );

  factory CatDraft.fromCat(Cat cat) => CatDraft(
    name: cat.name,
    gender: cat.gender,
    isNeutered: cat.isNeutered,
    themeColorIndex: cat.themeColorIndex,
    birthday: _fromTimestamp(cat.birthday),
    breed: cat.breed,
    adoptedAt: _fromTimestamp(cat.adoptedAt),
  );

  final String name;
  final Gender gender;
  final bool isNeutered;
  final int themeColorIndex;
  final DateTime? birthday;
  final String? breed;
  final DateTime? adoptedAt;
  final CatAvatarChange avatarChange;

  CatDraft normalized() {
    final String? trimmedBreed = breed?.trim();
    return copyWith(
      name: name.trim(),
      breed: trimmedBreed == null || trimmedBreed.isEmpty ? null : trimmedBreed,
      birthday: birthday == null ? null : _localDay(birthday!),
      adoptedAt: adoptedAt == null ? null : _localDay(adoptedAt!),
    );
  }

  CatDraftValidation validate(DateTime today) {
    final CatDraft draft = normalized();
    final DateTime lastDay = _localDay(today);
    final Map<String, String> errors = <String, String>{};
    if (draft.name.isEmpty) errors['name'] = '请输入猫咪名字';
    if (draft.birthday?.isAfter(lastDay) ?? false) {
      errors['birthday'] = '生日不能晚于今天';
    }
    if (draft.adoptedAt?.isAfter(lastDay) ?? false) {
      errors['adoptedAt'] = '领养日期不能晚于今天';
    } else if (draft.birthday != null &&
        draft.adoptedAt != null &&
        draft.adoptedAt!.isBefore(draft.birthday!)) {
      errors['adoptedAt'] = '领养日期不能早于生日';
    }
    // The six profile themes are a data contract, independent of UI colors.
    if (draft.themeColorIndex < 0 || draft.themeColorIndex >= 6) {
      errors['themeColorIndex'] = '请选择有效的主题颜色';
    }
    return CatDraftValidation(Map<String, String>.unmodifiable(errors));
  }

  CatDraft copyWith({
    String? name,
    Gender? gender,
    bool? isNeutered,
    int? themeColorIndex,
    Object? birthday = _unset,
    Object? breed = _unset,
    Object? adoptedAt = _unset,
    CatAvatarChange? avatarChange,
  }) => CatDraft(
    name: name ?? this.name,
    gender: gender ?? this.gender,
    isNeutered: isNeutered ?? this.isNeutered,
    themeColorIndex: themeColorIndex ?? this.themeColorIndex,
    birthday: birthday == _unset ? this.birthday : birthday as DateTime?,
    breed: breed == _unset ? this.breed : breed as String?,
    adoptedAt: adoptedAt == _unset ? this.adoptedAt : adoptedAt as DateTime?,
    avatarChange: avatarChange ?? this.avatarChange,
  );

  static DateTime? _fromTimestamp(int? value) =>
      value == null ? null : DateTime.fromMillisecondsSinceEpoch(value);

  static DateTime _localDay(DateTime value) {
    final DateTime local = value.toLocal();
    return DateTime(local.year, local.month, local.day);
  }
}

@immutable
class CatDraftValidation {
  const CatDraftValidation(this.errors);

  final Map<String, String> errors;

  bool get isValid => errors.isEmpty;
}

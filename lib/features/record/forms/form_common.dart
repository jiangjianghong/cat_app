import 'package:flutter/material.dart';

import '../../../data/models/record_draft.dart';

typedef DraftChanged = void Function(RecordDraft draft);

InputDecoration formDecoration(String hint) => InputDecoration(
      hintText: hint,
      filled: true,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
    );

void updateExtra(RecordDraft draft, DraftChanged onChanged, String key, Object? value) {
  final Map<String, Object?> extra = <String, Object?>{...draft.extra};
  if (value == null) {
    extra.remove(key);
  } else {
    extra[key] = value;
  }
  onChanged(draft.copyWith(extra: extra));
}

import 'package:flutter/material.dart';

import '../../../data/models/record_draft.dart';
import 'form_common.dart';

class SegmentedForm extends StatelessWidget {
  const SegmentedForm({required this.draft, this.onChanged, super.key});

  final RecordDraft draft;
  final DraftChanged? onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final option in draft.type.options)
          ChoiceChip(
            label: Text(option.label),
            selected: draft.vaccineKind == option.key,
            onSelected: (_) => updateExtra(draft, onChanged ?? (_) {}, 'vaccineKind', option.key),
          ),
      ],
    );
  }
}

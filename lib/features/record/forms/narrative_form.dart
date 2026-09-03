import 'package:flutter/material.dart';

import '../../../data/models/record_draft.dart';
import 'form_common.dart';

class NarrativeForm extends StatelessWidget {
  const NarrativeForm({required this.draft, this.onChanged, super.key});

  final RecordDraft draft;
  final DraftChanged? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('今天的心情', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          children: <Widget>[
            for (final option in draft.type.moodOptions)
              ChoiceChip(
                label: Text(option.label),
                selected: draft.mood == option.key,
                onSelected: (_) => updateExtra(draft, onChanged ?? (_) {}, 'mood', option.key),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          maxLines: 4,
          onChanged: (String value) => onChanged?.call(draft.copyWith(textValue: value)),
          decoration: formDecoration('写下今天的故事'),
        ),
      ],
    );
  }
}

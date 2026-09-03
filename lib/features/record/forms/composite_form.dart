import 'package:flutter/material.dart';

import '../../../data/models/record_draft.dart';
import 'form_common.dart';

class CompositeForm extends StatelessWidget {
  const CompositeForm({required this.draft, this.onChanged, super.key});

  final RecordDraft draft;
  final DraftChanged? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('发生了什么', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          children: <Widget>[
            for (final option in draft.type.anomalyOptions)
              ChoiceChip(
                label: Text(option.label),
                selected: draft.anomalyKind == option.key,
                onSelected: (_) => updateExtra(draft, onChanged ?? (_) {}, 'anomalyKind', option.key),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          maxLines: 3,
          onChanged: (String value) => onChanged?.call(draft.copyWith(textValue: value)),
          decoration: formDecoration('补充描述'),
        ),
      ],
    );
  }
}

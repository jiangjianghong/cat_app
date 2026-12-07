import 'package:flutter/material.dart';

import '../../../data/models/record_draft.dart';
import 'form_common.dart';

class NarrativeForm extends StatefulWidget {
  const NarrativeForm({required this.draft, this.onChanged, super.key});

  final RecordDraft draft;
  final DraftChanged? onChanged;

  @override
  State<NarrativeForm> createState() => _NarrativeFormState();
}

class _NarrativeFormState extends State<NarrativeForm> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.draft.textValue ?? '',
  );

  @override
  void didUpdateWidget(covariant NarrativeForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    final String expected = widget.draft.textValue ?? '';
    if (oldWidget.draft.textValue != widget.draft.textValue &&
        _controller.text.trim() != expected) {
      _controller.value = TextEditingValue(
        text: expected,
        selection: TextSelection.collapsed(offset: expected.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('今天的心情', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            for (final option in widget.draft.type.moodOptions)
              ChoiceChip(
                label: Text(option.label),
                selected: widget.draft.mood == option.key,
                onSelected: (bool selected) => updateExtra(
                  widget.draft,
                  widget.onChanged ?? (_) {},
                  'mood',
                  selected ? option.key : null,
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _controller,
          maxLines: 4,
          onChanged: (String value) =>
              widget.onChanged?.call(widget.draft.copyWith(textValue: value)),
          decoration: formDecoration('写下今天的故事'),
        ),
      ],
    );
  }
}

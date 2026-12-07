import 'package:flutter/material.dart';

import '../../../data/models/record_draft.dart';
import 'form_common.dart';

class CompositeForm extends StatefulWidget {
  const CompositeForm({required this.draft, this.onChanged, super.key});

  final RecordDraft draft;
  final DraftChanged? onChanged;

  @override
  State<CompositeForm> createState() => _CompositeFormState();
}

class _CompositeFormState extends State<CompositeForm> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.draft.textValue ?? '',
  );

  @override
  void didUpdateWidget(covariant CompositeForm oldWidget) {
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
        Text('发生了什么', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            for (final option in widget.draft.type.anomalyOptions)
              ChoiceChip(
                label: Text(option.label),
                selected: widget.draft.anomalyKind == option.key,
                onSelected: (_) => updateExtra(
                  widget.draft,
                  widget.onChanged ?? (_) {},
                  'anomalyKind',
                  option.key,
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _controller,
          maxLines: 3,
          onChanged: (String value) =>
              widget.onChanged?.call(widget.draft.copyWith(textValue: value)),
          decoration: formDecoration('补充描述'),
        ),
      ],
    );
  }
}

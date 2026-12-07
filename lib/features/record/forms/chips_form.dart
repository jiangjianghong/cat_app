import 'package:flutter/material.dart';

import '../../../core/widgets/chip_row.dart';
import '../../../data/models/record_draft.dart';
import 'form_common.dart';

class ChipsForm extends StatefulWidget {
  const ChipsForm({required this.draft, this.suggestions = const <String>[], this.onChanged, super.key});

  final RecordDraft draft;
  final List<String> suggestions;
  final DraftChanged? onChanged;

  @override
  State<ChipsForm> createState() => _ChipsFormState();
}

class _ChipsFormState extends State<ChipsForm> {
  late final TextEditingController _controller = TextEditingController(text: widget.draft.textValue);

  @override
  void didUpdateWidget(covariant ChipsForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    final String expected = widget.draft.textValue ?? '';
    if (oldWidget.draft.textValue != widget.draft.textValue &&
        _controller.text != expected) {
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
        if (widget.suggestions.isNotEmpty) ...<Widget>[
          Text('最近使用', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          ChipRow(values: widget.suggestions, onSelected: (String value) {
            _controller.text = value;
            widget.onChanged?.call(widget.draft.copyWith(textValue: value));
          }),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _controller,
          onChanged: (String value) => widget.onChanged?.call(widget.draft.copyWith(textValue: value)),
          decoration: formDecoration(widget.draft.type.entryHint ?? '请输入'),
        ),
      ],
    );
  }
}

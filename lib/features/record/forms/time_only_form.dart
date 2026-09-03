import 'package:flutter/material.dart';

import '../../../data/models/record_draft.dart';

class TimeOnlyForm extends StatelessWidget {
  const TimeOnlyForm({required this.draft, this.onChanged, super.key});

  final RecordDraft draft;
  final ValueChanged<RecordDraft>? onChanged;

  @override
  Widget build(BuildContext context) => const Text('无需填写其他内容');
}

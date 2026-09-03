import 'package:flutter/material.dart';

class ChipRow extends StatelessWidget {
  const ChipRow({required this.values, required this.onSelected, super.key});

  final List<String> values;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (final String value in values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                label: Text(value),
                onPressed: () => onSelected(value),
              ),
            ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/widgets/chip_row.dart';
import '../../../data/models/record_draft.dart';
import 'form_common.dart';

/// 添粮 / 换粮专属表单：支持选择操作类型、粮食品牌、重量以及维护常用品牌。
class FoodForm extends StatefulWidget {
  const FoodForm({
    required this.draft,
    this.favoriteBrands = const <String>[],
    this.recentBrands = const <String>[],
    this.onChanged,
    this.onAddFavoriteBrand,
    this.onRemoveFavoriteBrand,
    super.key,
  });

  final RecordDraft draft;
  final List<String> favoriteBrands;
  final List<String> recentBrands;
  final DraftChanged? onChanged;
  final ValueChanged<String>? onAddFavoriteBrand;
  final ValueChanged<String>? onRemoveFavoriteBrand;

  @override
  State<FoodForm> createState() => _FoodFormState();
}

class _FoodFormState extends State<FoodForm> {
  static const List<double> _gramPresets = <double>[50, 100, 200, 500];
  static const List<double> _kilogramPresets = <double>[1, 1.5, 2, 5];

  late final TextEditingController _brandController = TextEditingController(
    text: widget.draft.textValue ?? '',
  );
  late final TextEditingController _weightController = TextEditingController(
    text: _formatWeightInput(widget.draft.foodWeight),
  );

  @override
  void didUpdateWidget(covariant FoodForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    final String expectedBrand = widget.draft.textValue ?? '';
    if (oldWidget.draft.textValue != widget.draft.textValue &&
        _brandController.text.trim() != expectedBrand) {
      _brandController.value = TextEditingValue(
        text: expectedBrand,
        selection: TextSelection.collapsed(offset: expectedBrand.length),
      );
    }
    if (oldWidget.draft.foodWeight != widget.draft.foodWeight &&
        !widget.draft.foodWeightInvalid) {
      final double? current = double.tryParse(_weightController.text.trim());
      if (current != widget.draft.foodWeight) {
        final String expectedWeight = _formatWeightInput(
          widget.draft.foodWeight,
        );
        _weightController.value = TextEditingValue(
          text: expectedWeight,
          selection: TextSelection.collapsed(offset: expectedWeight.length),
        );
      }
    }
  }

  @override
  void dispose() {
    _brandController.dispose();
    _weightController.dispose();
    super.dispose();
  }

  String get _selectedAction =>
      widget.draft.foodAction ?? (widget.draft.isEditing ? 'switch' : 'refill');

  String get _unit => widget.draft.foodWeightUnit;

  void _updateExtra(void Function(Map<String, Object?> next) mutate) {
    final Map<String, Object?> next = <String, Object?>{...widget.draft.extra};
    mutate(next);
    widget.onChanged?.call(widget.draft.copyWith(extra: next));
  }

  void _selectAction(String action) {
    _updateExtra((Map<String, Object?> next) {
      next['foodAction'] = action;
    });
  }

  void _selectBrand(String brand) {
    _brandController.value = TextEditingValue(
      text: brand,
      selection: TextSelection.collapsed(offset: brand.length),
    );
    widget.onChanged?.call(widget.draft.copyWith(textValue: brand));
    setState(() {});
  }

  void _onBrandChanged(String value) {
    widget.onChanged?.call(widget.draft.copyWith(textValue: value));
    setState(() {});
  }

  void _selectUnit(String unit) {
    _updateExtra((Map<String, Object?> next) {
      next['foodWeightUnit'] = unit;
    });
  }

  void _onWeightChanged(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      _updateExtra((Map<String, Object?> next) {
        next.remove('foodWeight');
        next.remove('foodWeightInvalid');
      });
      return;
    }
    final double? parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite) {
      _updateExtra((Map<String, Object?> next) {
        next.remove('foodWeight');
        next['foodWeightInvalid'] = true;
      });
      return;
    }
    _updateExtra((Map<String, Object?> next) {
      next['foodWeight'] = parsed;
      next['foodWeightUnit'] = _unit;
      next.remove('foodWeightInvalid');
    });
  }

  void _selectWeightPreset(double value) {
    final String formatted = _formatWeightInput(value);
    _weightController.value = TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
    _updateExtra((Map<String, Object?> next) {
      next['foodWeight'] = value;
      next['foodWeightUnit'] = _unit;
      next.remove('foodWeightInvalid');
    });
  }

  static String _formatWeightInput(double? value) {
    if (value == null || !value.isFinite) return '';
    if (value == value.roundToDouble()) return value.toInt().toString();
    return value
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  @override
  Widget build(BuildContext context) {
    final String typedBrand = _brandController.text.trim();
    final bool isFavorite =
        typedBrand.isNotEmpty && widget.favoriteBrands.contains(typedBrand);
    final bool canAddFavorite =
        typedBrand.isNotEmpty &&
        typedBrand.length <= 64 &&
        !isFavorite &&
        widget.onAddFavoriteBrand != null;
    final List<String> recentOnly = widget.recentBrands
        .where((String brand) => !widget.favoriteBrands.contains(brand))
        .toList(growable: false);
    final List<double> presets = _unit == 'kg'
        ? _kilogramPresets
        : _gramPresets;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            ChoiceChip(
              key: const ValueKey<String>('food-action-refill'),
              avatar: const Icon(Icons.add_circle_outline, size: 18),
              label: const Text('添粮'),
              selected: _selectedAction == 'refill',
              onSelected: (_) => _selectAction('refill'),
            ),
            ChoiceChip(
              key: const ValueKey<String>('food-action-switch'),
              avatar: const Icon(Icons.swap_horiz_rounded, size: 18),
              label: const Text('换粮'),
              selected: _selectedAction == 'switch',
              onSelected: (_) => _selectAction('switch'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (widget.favoriteBrands.isNotEmpty) ...<Widget>[
          Text('常用品牌', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final String brand in widget.favoriteBrands)
                InputChip(
                  key: ValueKey<String>('favorite-brand-$brand'),
                  avatar: Icon(
                    Icons.star_rounded,
                    size: 16,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  label: Text(brand),
                  selected: typedBrand == brand,
                  onPressed: () => _selectBrand(brand),
                  onDeleted: widget.onRemoveFavoriteBrand == null
                      ? null
                      : () => widget.onRemoveFavoriteBrand!(brand),
                  deleteButtonTooltipMessage: '移出常用品牌',
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (recentOnly.isNotEmpty) ...<Widget>[
          Text('最近使用', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          ChipRow(values: recentOnly, onSelected: _selectBrand),
          const SizedBox(height: 12),
        ],
        Text('粮食品牌', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey<String>('food-brand-field'),
          controller: _brandController,
          onChanged: _onBrandChanged,
          decoration: formDecoration(
            widget.draft.type.entryHint ?? '例如：渴望、皇家',
          ),
        ),
        if (canAddFavorite) ...<Widget>[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey<String>('add-favorite-brand'),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
              ),
              onPressed: () => widget.onAddFavoriteBrand?.call(typedBrand),
              icon: const Icon(Icons.star_border_rounded, size: 18),
              label: Text(
                '添加到常用品牌（$typedBrand）',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            Text('重量（可选）', style: Theme.of(context).textTheme.labelLarge),
            ChoiceChip(
              key: const ValueKey<String>('food-unit-g'),
              label: const Text('g'),
              selected: _unit == 'g',
              visualDensity: VisualDensity.compact,
              onSelected: (_) => _selectUnit('g'),
            ),
            ChoiceChip(
              key: const ValueKey<String>('food-unit-kg'),
              label: const Text('kg'),
              selected: _unit == 'kg',
              visualDensity: VisualDensity.compact,
              onSelected: (_) => _selectUnit('kg'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey<String>('food-weight-field'),
          controller: _weightController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
          ],
          onChanged: _onWeightChanged,
          decoration: formDecoration('例如：${_unit == 'kg' ? '1.5' : '100'}')
              .copyWith(suffixText: _unit),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            for (final double preset in presets)
              ActionChip(
                key: ValueKey<String>(
                  'food-weight-preset-${_formatWeightInput(preset)}-$_unit',
                ),
                visualDensity: VisualDensity.compact,
                label: Text('${_formatWeightInput(preset)} $_unit'),
                onPressed: () => _selectWeightPreset(preset),
              ),
          ],
        ),
      ],
    );
  }
}

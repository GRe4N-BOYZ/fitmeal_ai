import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/chain_preset.dart';
import '../../models/meal.dart';
import '../../models/unit_preset.dart';

/// 食事記録編集ボトムシートの返却結果。
class MealEditResult {
  /// 保存が確定された場合の更新後 Meal。
  final Meal? updatedMeal;

  /// シート内の削除ボタンが押された場合は true（確認ダイアログは呼び出し元で表示する）。
  final bool deleteRequested;

  const MealEditResult({
    this.updatedMeal,
    this.deleteRequested = false,
  });
}

/// 登録済みの食事記録をタップして量・食事区分・日付を編集するボトムシート。
///
/// 100gあたりの栄養素と foodId は元の記録から引き継ぎ、量・区分・日付のみを更新する。
class MealEditSheet extends StatefulWidget {
  final Meal initialMeal;

  /// 重量未公表の外食プリセット記録を「食分」基準で編集するための参照（該当しなければ null）。
  final ChainPreset? matchedChainPreset;

  /// 推定値のプリセット（家庭料理・一部外食など）かどうか。
  final bool isEstimated;

  /// 食品に紐づく単位候補（あればタップで量を再選択できる）。
  final List<UnitOption> unitOptions;

  /// 量感係数（少なめ / ふつう / 多め）。
  final List<AmountLevel> amountLevels;

  const MealEditSheet({
    super.key,
    required this.initialMeal,
    this.matchedChainPreset,
    this.isEstimated = false,
    this.unitOptions = const [],
    this.amountLevels = const [
      AmountLevel(label: '少なめ', factor: 0.7),
      AmountLevel(label: 'ふつう', factor: 1.0),
      AmountLevel(label: '多め', factor: 1.3),
    ],
  });

  @override
  State<MealEditSheet> createState() => _MealEditSheetState();
}

class _MealEditSheetState extends State<MealEditSheet> {
  late final TextEditingController _quantityController;
  late MealType _selectedMealType;
  late DateTime _selectedDate;

  UnitOption? _selectedUnit;
  AmountLevel? _selectedAmountLevel;
  String? _errorMessage;

  bool get _isServingCountMode =>
      widget.matchedChainPreset != null &&
      !widget.matchedChainPreset!.hasServingGrams;

  @override
  void initState() {
    super.initState();
    _selectedMealType = widget.initialMeal.mealType;
    _selectedDate = dateOnly(widget.initialMeal.date);

    final initialDisplayAmount = _isServingCountMode
        ? widget.matchedChainPreset!.servingsForQuantity(
            widget.initialMeal.quantity,
          )
        : widget.initialMeal.quantity;
    _quantityController = TextEditingController(
      text: _formatNumber(initialDisplayAmount),
    );
  }

  @override
  void dispose() {
    _quantityController.dispose();
    super.dispose();
  }

  String _formatNumber(double value) {
    return value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
  }

  String _formatDateLabel(DateTime date) {
    return '${date.year}年${date.month}月${date.day}日';
  }

  void _moveDate(int days) {
    setState(() {
      _selectedDate = DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day + days,
      );
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(2100, 12, 31),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      _selectedDate = dateOnly(picked);
    });
  }

  AmountLevel get _defaultAmountLevel {
    for (final level in widget.amountLevels) {
      if (level.factor == 1.0) {
        return level;
      }
    }
    return widget.amountLevels.isNotEmpty
        ? widget.amountLevels.first
        : const AmountLevel(label: 'ふつう', factor: 1.0);
  }

  void _selectUnit(UnitOption option) {
    setState(() {
      _errorMessage = null;
      _selectedUnit = option;
      _selectedAmountLevel ??= _defaultAmountLevel;
      if (_isServingCountMode) {
        _quantityController.text = _formatNumber(_selectedAmountLevel!.factor);
      } else {
        final grams = option.applyFactor(_selectedAmountLevel!.factor);
        _quantityController.text = _formatNumber(grams);
      }
    });
  }

  void _selectAmountLevel(AmountLevel level) {
    final unit = _selectedUnit ??
        (widget.unitOptions.isNotEmpty ? widget.unitOptions.first : null);
    if (unit == null) {
      return;
    }
    setState(() {
      _errorMessage = null;
      _selectedUnit = unit;
      _selectedAmountLevel = level;
      if (_isServingCountMode) {
        _quantityController.text = _formatNumber(level.factor);
      } else {
        final grams = unit.applyFactor(level.factor);
        _quantityController.text = _formatNumber(grams);
      }
    });
  }

  double? _resolveQuantityForSave() {
    final inputValue = double.tryParse(_quantityController.text.trim());
    if (inputValue == null || inputValue <= 0) {
      return null;
    }
    if (_isServingCountMode) {
      return widget.matchedChainPreset!.quantityForServings(inputValue);
    }
    return inputValue;
  }

  void _save() {
    final resolvedQuantity = _resolveQuantityForSave();
    if (resolvedQuantity == null) {
      setState(() {
        _errorMessage = _isServingCountMode
            ? '0より大きい食分を入力してください'
            : '0より大きいグラム数を入力してください';
      });
      return;
    }

    final updated = widget.initialMeal.copyWith(
      mealType: _selectedMealType,
      quantity: resolvedQuantity,
      date: updateMealDatePreservingTime(
        widget.initialMeal.date,
        _selectedDate,
      ),
    );
    Navigator.pop(context, MealEditResult(updatedMeal: updated));
  }

  void _requestDelete() {
    Navigator.pop(context, const MealEditResult(deleteRequested: true));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    final previewQuantity = _resolveQuantityForSave();
    final previewMeal = previewQuantity != null
        ? widget.initialMeal.copyWith(quantity: previewQuantity)
        : null;

    return Container(
      key: const Key('meal_edit_sheet'),
      decoration: BoxDecoration(
        color: AppColors.cardSurface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppTheme.cardRadius),
        ),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('食事記録を編集', style: textTheme.labelMedium),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              widget.initialMeal.foodName,
                              style: textTheme.titleLarge,
                            ),
                          ),
                          if (widget.isEstimated ||
                              widget.matchedChainPreset?.estimated == true) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.fat.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '推定',
                                style: textTheme.labelSmall?.copyWith(
                                  color: AppColors.fat,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                  tooltip: '閉じる',
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text('食事区分', style: textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: MealType.values.map((mealType) {
                return ChoiceChip(
                  key: Key('edit_meal_type_${mealType.name}'),
                  label: Text('${mealType.emoji} ${mealType.label}'),
                  selected: _selectedMealType == mealType,
                  onSelected: (_) {
                    setState(() {
                      _selectedMealType = mealType;
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Text('日付', style: textTheme.titleSmall),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                children: [
                  IconButton(
                    key: const Key('edit_meal_date_prev'),
                    onPressed: () => _moveDate(-1),
                    icon: const Icon(Icons.chevron_left),
                    tooltip: '前日にする',
                    visualDensity: VisualDensity.compact,
                  ),
                  Expanded(
                    child: InkWell(
                      key: const Key('edit_meal_date_picker'),
                      onTap: _pickDate,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.calendar_today, size: 15),
                            const SizedBox(width: 6),
                            Text(
                              _formatDateLabel(_selectedDate),
                              style: textTheme.titleSmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('edit_meal_date_next'),
                    onPressed: () => _moveDate(1),
                    icon: const Icon(Icons.chevron_right),
                    tooltip: '翌日にする',
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text('量', style: textTheme.titleSmall),
            const SizedBox(height: 8),
            if (widget.unitOptions.isNotEmpty) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: widget.unitOptions.map((option) {
                  final label = _isServingCountMode
                      ? option.unit
                      : '${option.unit} (${_formatNumber(option.grams)}g)';
                  return ChoiceChip(
                    label: Text(label),
                    selected:
                        _selectedUnit?.unit == option.unit &&
                        _selectedUnit?.grams == option.grams,
                    onSelected: (_) => _selectUnit(option),
                  );
                }).toList(),
              ),
              if (widget.amountLevels.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.amountLevels.map((level) {
                    return ChoiceChip(
                      label: Text(level.label),
                      selected: _selectedAmountLevel?.label == level.label,
                      onSelected: (_) => _selectAmountLevel(level),
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 10),
            ],
            TextField(
              key: const Key('edit_meal_quantity_field'),
              controller: _quantityController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) {
                setState(() {
                  _errorMessage = null;
                  _selectedUnit = null;
                  _selectedAmountLevel = null;
                });
              },
              decoration: InputDecoration(
                hintText: _isServingCountMode ? '例：1' : '例：150',
                suffixText: _isServingCountMode ? '食分' : 'g',
                errorText: _errorMessage,
              ),
            ),
            if (previewMeal != null) ...[
              const SizedBox(height: 12),
              Container(
                key: const Key('edit_meal_nutrition_preview'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${previewMeal.calories.toStringAsFixed(0)} kcal / '
                  'P ${previewMeal.protein.toStringAsFixed(1)} g / '
                  'F ${previewMeal.fat.toStringAsFixed(1)} g / '
                  'C ${previewMeal.carbs.toStringAsFixed(1)} g',
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.calories,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              key: const Key('save_edited_meal_button'),
              onPressed: _save,
              icon: const Icon(Icons.check),
              label: const Text('変更を保存'),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              key: const Key('delete_meal_in_sheet_button'),
              onPressed: _requestDelete,
              style: TextButton.styleFrom(
                foregroundColor: colorScheme.error,
              ),
              icon: const Icon(Icons.delete_outline),
              label: const Text('この記録を削除'),
            ),
          ],
        ),
      ),
    );
  }
}

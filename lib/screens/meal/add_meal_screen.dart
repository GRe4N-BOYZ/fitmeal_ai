import 'package:flutter/material.dart';

import '../../models/food.dart';
import '../../models/meal.dart';
import '../../models/unit_preset.dart';
import '../../services/food_database.dart';
import '../../services/unit_preset_database.dart';

class AddMealScreen extends StatefulWidget {
  final FoodDatabase? foodDatabase;
  final UnitPresetDatabase? unitPresetDatabase;

  const AddMealScreen({
    super.key,
    this.foodDatabase,
    this.unitPresetDatabase,
  });

  @override
  State<AddMealScreen> createState() => _AddMealScreenState();
}

class _AddMealScreenState extends State<AddMealScreen> {
  final TextEditingController foodController = TextEditingController();
  final TextEditingController quantityController = TextEditingController();

  String selectedMeal = "朝食";

  FoodDatabase? foodDb;
  UnitPresetDatabase? unitDb;
  Food? selectedFood;
  List<Food> candidates = [];

  // 選択中の食品に対応する単位候補と、現在の単位・量感の選択状態
  List<UnitOption> unitOptions = [];
  UnitOption? selectedUnit;
  AmountLevel? selectedAmountLevel;

  @override
  void initState() {
    super.initState();

    if (widget.foodDatabase != null) {
      foodDb = widget.foodDatabase;
    } else {
      FoodDatabase.load().then((db) {
        if (!mounted) {
          return;
        }
        setState(() {
          foodDb = db;
        });
      });
    }

    if (widget.unitPresetDatabase != null) {
      unitDb = widget.unitPresetDatabase;
    } else {
      UnitPresetDatabase.load().then((db) {
        if (!mounted) {
          return;
        }
        setState(() {
          unitDb = db;
          // 単位DBの読み込み前に食品が選ばれていた場合も単位候補を反映する
          if (selectedFood != null && unitOptions.isEmpty) {
            _applyDefaultUnitFor(selectedFood!, db);
          }
        });
      });
    }
  }

  @override
  void dispose() {
    foodController.dispose();
    quantityController.dispose();
    super.dispose();
  }

  void _onFoodChanged(String value) {
    setState(() {
      // 入力が変わったら選択済み食品と単位・量感の選択を解除する
      selectedFood = null;
      unitOptions = [];
      selectedUnit = null;
      selectedAmountLevel = null;

      final db = foodDb;
      if (db == null || value.trim().isEmpty) {
        candidates = [];
      } else {
        candidates = db.search(value.trim()).take(8).toList();
      }
    });
  }

  void _selectFood(Food food, {String? displayName}) {
    setState(() {
      selectedFood = food;
      foodController.text = displayName ?? food.name;
      candidates = [];

      final db = unitDb;
      if (db != null) {
        _applyDefaultUnitFor(food, db);
      } else {
        unitOptions = [];
        selectedUnit = null;
        selectedAmountLevel = null;
      }
    });
  }

  /// 定番食品プリセット（ごはん・食パン・卵など）から1タップで食品を選ぶ
  void _selectPreset(FoodUnitPreset preset) {
    final food = foodDb?.byId(preset.foodId);
    if (food == null) {
      return;
    }
    _selectFood(food, displayName: preset.label);
  }

  /// 食品に対応する単位候補をセットし、先頭の単位×「ふつう」を自動でグラム欄へ反映する
  void _applyDefaultUnitFor(Food food, UnitPresetDatabase db) {
    unitOptions = db.optionsFor(food);
    if (unitOptions.isEmpty) {
      selectedUnit = null;
      selectedAmountLevel = null;
      return;
    }

    selectedUnit = unitOptions.first;
    selectedAmountLevel = db.defaultAmountLevel;
    final grams = selectedUnit!.applyFactor(selectedAmountLevel!.factor);
    quantityController.text = _formatGrams(grams);
  }

  void _selectUnit(UnitOption option) {
    final db = unitDb;
    if (db == null) {
      return;
    }
    setState(() {
      selectedUnit = option;
      selectedAmountLevel ??= db.defaultAmountLevel;
      final grams = option.applyFactor(selectedAmountLevel!.factor);
      quantityController.text = _formatGrams(grams);
    });
  }

  void _selectAmountLevel(AmountLevel level) {
    // グラム手入力後でも量感を押し直せるよう、未選択時は先頭単位を使う
    final unit =
        selectedUnit ?? (unitOptions.isNotEmpty ? unitOptions.first : null);
    if (unit == null) {
      return;
    }
    setState(() {
      selectedUnit = unit;
      selectedAmountLevel = level;
      final grams = unit.applyFactor(level.factor);
      quantityController.text = _formatGrams(grams);
    });
  }

  void _onQuantityChanged(String value) {
    setState(() {
      // グラムを直接編集したら、単位・量感の選択表示との食い違いを防ぐため解除する
      selectedUnit = null;
      selectedAmountLevel = null;
    });
  }

  String _formatGrams(double grams) {
    return grams == grams.roundToDouble()
        ? grams.toStringAsFixed(0)
        : grams.toStringAsFixed(1);
  }

  Widget _buildQuickPresets() {
    final db = unitDb;
    if (foodDb == null ||
        db == null ||
        db.presets.isEmpty ||
        selectedFood != null ||
        foodController.text.trim().isNotEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "よく使う食品から選ぶ",
            style: TextStyle(fontSize: 13, color: Colors.grey),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: db.presets
                .map(
                  (preset) => ActionChip(
                    label: Text(preset.label),
                    onPressed: () => _selectPreset(preset),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildUnitAndAmountSelector() {
    final db = unitDb;
    if (selectedFood == null || db == null || unitOptions.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "単位",
            style: TextStyle(fontSize: 13, color: Colors.grey),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: unitOptions
                .map(
                  (option) => ChoiceChip(
                    label: Text(
                      "${option.unit} (${_formatGrams(option.grams)}g)",
                    ),
                    selected: selectedUnit?.unit == option.unit &&
                        selectedUnit?.grams == option.grams,
                    onSelected: (_) => _selectUnit(option),
                  ),
                )
                .toList(),
          ),
          if (db.amountLevels.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              "量感",
              style: TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: db.amountLevels
                  .map(
                    (level) => ChoiceChip(
                      label: Text(level.label),
                      selected: selectedAmountLevel?.label == level.label,
                      onSelected: (_) => _selectAmountLevel(level),
                    ),
                  )
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNutritionPreview() {
    final food = selectedFood;
    final grams = double.tryParse(quantityController.text);
    if (food == null || grams == null || grams <= 0) {
      return const SizedBox.shrink();
    }

    final scaled = food.scale(grams);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "この量（${_formatGrams(grams)} g）の目安",
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                "${scaled.kcal?.toStringAsFixed(0) ?? '-'} kcal / "
                "P ${scaled.protein?.toStringAsFixed(1) ?? '-'} g / "
                "F ${scaled.fat?.toStringAsFixed(1) ?? '-'} g / "
                "C ${scaled.carbs?.toStringAsFixed(1) ?? '-'} g",
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("食事を追加"),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "食事の種類",
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: selectedMeal,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(
                  value: "朝食",
                  child: Text("🍳 朝食"),
                ),
                DropdownMenuItem(
                  value: "昼食",
                  child: Text("🍱 昼食"),
                ),
                DropdownMenuItem(
                  value: "夕食",
                  child: Text("🌙 夕食"),
                ),
                DropdownMenuItem(
                  value: "間食",
                  child: Text("🍪 間食"),
                ),
              ],
              onChanged: (value) {
                if (value == null) {
                  return;
                }

                setState(() {
                  selectedMeal = value;
                });
              },
            ),
            const SizedBox(height: 24),
            const Text(
              "食品名",
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: foodController,
              onChanged: _onFoodChanged,
              decoration: const InputDecoration(
                hintText: "例：鶏むね肉",
                border: OutlineInputBorder(),
              ),
            ),
            _buildQuickPresets(),
            if (candidates.isNotEmpty)
              Card(
                margin: const EdgeInsets.only(top: 8),
                child: Column(
                  children: candidates
                      .map(
                        (food) => ListTile(
                          dense: true,
                          title: Text(food.name),
                          subtitle: Text(
                            "100gあたり ${food.kcal?.toStringAsFixed(0) ?? '-'} kcal",
                          ),
                          onTap: () => _selectFood(food),
                        ),
                      )
                      .toList(),
                ),
              ),
            if (selectedFood != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  "100gあたり: ${selectedFood!.kcal?.toStringAsFixed(0) ?? '-'} kcal / "
                  "P ${selectedFood!.protein?.toStringAsFixed(1) ?? '-'} g / "
                  "F ${selectedFood!.fat?.toStringAsFixed(1) ?? '-'} g / "
                  "C ${selectedFood!.carbs?.toStringAsFixed(1) ?? '-'} g",
                  style: const TextStyle(color: Colors.grey),
                ),
              ),
            const SizedBox(height: 24),
            const Text(
              "数量",
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            _buildUnitAndAmountSelector(),
            TextField(
              controller: quantityController,
              onChanged: _onQuantityChanged,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                hintText: "例：150（単位で選べないときは直接入力）",
                suffixText: "g",
                border: OutlineInputBorder(),
              ),
            ),
            _buildNutritionPreview(),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  final food = foodController.text.trim();
                  final quantity = double.tryParse(
                    quantityController.text.trim(),
                  );

                  if (food.isEmpty || quantity == null || quantity <= 0) {
                    return;
                  }

                  // 食品が成分表から選ばれていればその値を使う。
                  // 未選択（自由入力）の場合は栄養素0として登録する。
                  final selected = selectedFood;
                  final meal = Meal(
                    type: selectedMeal,
                    foodName: food,
                    quantity: quantity,
                    foodId: selected?.id,
                    date: DateTime.now(),
                    caloriesPer100g: selected?.kcal ?? 0,
                    proteinPer100g: selected?.protein ?? 0,
                    fatPer100g: selected?.fat ?? 0,
                    carbsPer100g: selected?.carbs ?? 0,
                  );

                  Navigator.pop(
                    context,
                    meal,
                  );
                },
                icon: const Icon(Icons.check),
                label: const Text("保存"),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              "出典: 日本食品標準成分表（八訂）増補2023年（文部科学省）から引用。単位のgは目安量です。",
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}

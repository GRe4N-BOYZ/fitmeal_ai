import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/food.dart';
import '../../models/meal.dart';
import '../../models/unit_preset.dart';
import '../../services/food_database.dart';
import '../../services/meal_storage.dart';
import '../../services/unit_preset_database.dart';

class AddMealScreen extends StatefulWidget {
  final FoodDatabase? foodDatabase;
  final UnitPresetDatabase? unitPresetDatabase;

  /// スロットから渡される初期の食事区分。未指定時は現在時刻から自動判定する。
  final MealType? initialMealType;

  /// 区分自動判定の基準日時（テストから時刻を固定するための任意パラメータ）。
  final DateTime? initialDateTime;

  /// 「最近の記録」抽出元の履歴一覧。未指定時は MealStorage から読み込む。
  final List<Meal>? recentMeals;

  const AddMealScreen({
    super.key,
    this.foodDatabase,
    this.unitPresetDatabase,
    this.initialMealType,
    this.initialDateTime,
    this.recentMeals,
  });

  @override
  State<AddMealScreen> createState() => _AddMealScreenState();
}

class _AddMealScreenState extends State<AddMealScreen> {
  final TextEditingController foodController = TextEditingController();
  final TextEditingController quantityController = TextEditingController();
  final MealStorage mealStorage = MealStorage();

  late MealType selectedMealType;

  FoodDatabase? foodDb;
  UnitPresetDatabase? unitDb;
  Food? selectedFood;

  // 履歴から選んだ食品が成分表DBに無い場合でも、100gあたりの栄養素を引き継ぐために保持する
  Meal? selectedRecentMeal;

  List<Food> candidates = [];
  List<Meal> recentMeals = [];

  // 選択中の食品に対応する単位候補と、現在の単位・量感の選択状態
  List<UnitOption> unitOptions = [];
  UnitOption? selectedUnit;
  AmountLevel? selectedAmountLevel;

  @override
  void initState() {
    super.initState();

    // スロットから区分が渡されていればそれを初期値にし、未指定時は時刻から自動判定する
    selectedMealType =
        widget.initialMealType ??
        inferMealType(widget.initialDateTime ?? DateTime.now());

    if (widget.recentMeals != null) {
      recentMeals = extractRecentUniqueMeals(widget.recentMeals!);
    } else {
      _loadRecentMeals();
    }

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

  Future<void> _loadRecentMeals() async {
    try {
      final loaded = await mealStorage.loadMeals();
      if (!mounted) {
        return;
      }
      setState(() {
        recentMeals = extractRecentUniqueMeals(loaded);
      });
    } catch (_) {
      // テスト環境などで SharedPreferences が未初期化の場合は履歴なしとして扱う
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
      // 入力が変わったら選択済み食品・履歴選択・単位・量感の選択を解除する
      selectedFood = null;
      selectedRecentMeal = null;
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

  void _clearFoodSelection() {
    setState(() {
      foodController.clear();
      quantityController.clear();
      selectedFood = null;
      selectedRecentMeal = null;
      candidates = [];
      unitOptions = [];
      selectedUnit = null;
      selectedAmountLevel = null;
    });
  }

  void _selectFood(Food food, {String? displayName}) {
    setState(() {
      selectedFood = food;
      selectedRecentMeal = null;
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

  /// 「最近の記録」から食品を選択状態にする。
  /// 過去のグラム量は引き継がず、量はこの場で改めて選ぶ。
  void _selectRecentMeal(Meal meal) {
    final food = meal.foodId != null ? foodDb?.byId(meal.foodId!) : null;
    if (food != null) {
      _selectFood(food, displayName: meal.foodName);
      return;
    }

    // DBに紐付かない手入力食品などは、食品名と100gあたり栄養素のみ引き継ぎ、数量は空にする
    setState(() {
      selectedFood = null;
      selectedRecentMeal = meal;
      foodController.text = meal.foodName;
      quantityController.clear();
      candidates = [];
      unitOptions = [];
      selectedUnit = null;
      selectedAmountLevel = null;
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

  Widget _buildMealTypeSelector() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: MealType.values.map((mealType) {
            final isSelected = selectedMealType == mealType;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text("${mealType.emoji} ${mealType.label}"),
                selected: isSelected,
                onSelected: (_) {
                  setState(() {
                    selectedMealType = mealType;
                  });
                },
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildRecentMeals() {
    if (recentMeals.isEmpty ||
        selectedFood != null ||
        selectedRecentMeal != null ||
        foodController.text.trim().isNotEmpty) {
      return const SizedBox.shrink();
    }

    final textTheme = Theme.of(context).textTheme;

    return Padding(
      key: const Key('recent_meals_section'),
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "最近の記録",
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: recentMeals
                .map(
                  (meal) => ActionChip(
                    avatar: const Icon(Icons.history, size: 16),
                    label: Text(meal.foodName),
                    onPressed: () => _selectRecentMeal(meal),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickPresets() {
    final db = unitDb;
    if (foodDb == null ||
        db == null ||
        db.presets.isEmpty ||
        selectedFood != null ||
        selectedRecentMeal != null ||
        foodController.text.trim().isNotEmpty) {
      return const SizedBox.shrink();
    }

    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "よく使う食品から選ぶ",
            style: textTheme.bodySmall,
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

    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "単位",
            style: textTheme.bodySmall,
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
                    selected:
                        selectedUnit?.unit == option.unit &&
                        selectedUnit?.grams == option.grams,
                    onSelected: (_) => _selectUnit(option),
                  ),
                )
                .toList(),
          ),
          if (db.amountLevels.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              "量感",
              style: textTheme.bodySmall,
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

  Widget _buildSelectedPer100gInfo() {
    final textTheme = Theme.of(context).textTheme;
    final food = selectedFood;
    final recent = selectedRecentMeal;
    if (food == null && recent == null) {
      return const SizedBox.shrink();
    }

    final kcal = food != null ? food.kcal : recent!.caloriesPer100g;
    final protein = food != null ? food.protein : recent!.proteinPer100g;
    final fat = food != null ? food.fat : recent!.fatPer100g;
    final carbs = food != null ? food.carbs : recent!.carbsPer100g;

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        "100gあたり: ${kcal?.toStringAsFixed(0) ?? '-'} kcal / "
        "P ${protein?.toStringAsFixed(1) ?? '-'} g / "
        "F ${fat?.toStringAsFixed(1) ?? '-'} g / "
        "C ${carbs?.toStringAsFixed(1) ?? '-'} g",
        style: textTheme.bodySmall,
      ),
    );
  }

  Widget _buildNutritionPreview() {
    final grams = double.tryParse(quantityController.text);
    if (grams == null || grams <= 0) {
      return const SizedBox.shrink();
    }

    final food = selectedFood;
    final recent = selectedRecentMeal;
    if (food == null && recent == null) {
      return const SizedBox.shrink();
    }

    final double? kcal;
    final double? protein;
    final double? fat;
    final double? carbs;

    if (food != null) {
      final scaled = food.scale(grams);
      kcal = scaled.kcal;
      protein = scaled.protein;
      fat = scaled.fat;
      carbs = scaled.carbs;
    } else {
      kcal = recent!.caloriesPer100g * grams / 100;
      protein = recent.proteinPer100g * grams / 100;
      fat = recent.fatPer100g * grams / 100;
      carbs = recent.carbsPer100g * grams / 100;
    }

    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "この量（${_formatGrams(grams)} g）の目安",
                style: textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(
                "${kcal?.toStringAsFixed(0) ?? '-'} kcal / "
                "P ${protein?.toStringAsFixed(1) ?? '-'} g / "
                "F ${fat?.toStringAsFixed(1) ?? '-'} g / "
                "C ${carbs?.toStringAsFixed(1) ?? '-'} g",
                style: textTheme.bodyMedium?.copyWith(
                  color: AppColors.calories,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _saveMeal() {
    final food = foodController.text.trim();
    final quantity = double.tryParse(quantityController.text.trim());

    if (food.isEmpty || quantity == null || quantity <= 0) {
      return;
    }

    // 食品が成分表から選ばれていればその値を使う。
    // 履歴からの非DB食品の場合は100gあたり栄養素を引き継ぎ、完全手入力は0で登録する。
    final selected = selectedFood;
    final recent = selectedRecentMeal;
    final meal = Meal(
      mealType: selectedMealType,
      foodName: food,
      quantity: quantity,
      foodId: selected?.id ?? recent?.foodId,
      date: DateTime.now(),
      caloriesPer100g: selected?.kcal ?? recent?.caloriesPer100g ?? 0,
      proteinPer100g: selected?.protein ?? recent?.proteinPer100g ?? 0,
      fatPer100g: selected?.fat ?? recent?.fatPer100g ?? 0,
      carbsPer100g: selected?.carbs ?? recent?.carbsPer100g ?? 0,
    );

    Navigator.pop(context, meal);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text("${selectedMealType.emoji} ${selectedMealType.label}を追加"),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(54),
          child: _buildMealTypeSelector(),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: foodController,
              onChanged: _onFoodChanged,
              decoration: InputDecoration(
                hintText: "食品を検索（例：鶏むね肉、ごはん）",
                prefixIcon: const Icon(Icons.search),
                suffixIcon: foodController.text.isNotEmpty
                    ? IconButton(
                        tooltip: "クリア",
                        onPressed: _clearFoodSelection,
                        icon: const Icon(Icons.close),
                      )
                    : null,
              ),
            ),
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
            _buildSelectedPer100gInfo(),
            _buildRecentMeals(),
            _buildQuickPresets(),
            const SizedBox(height: 24),
            Text(
              "数量",
              style: textTheme.titleMedium,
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
              ),
            ),
            _buildNutritionPreview(),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saveMeal,
                icon: const Icon(Icons.check),
                label: const Text("保存"),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              "出典: 日本食品標準成分表（八訂）増補2023年（文部科学省）から引用。単位のgは目安量です。",
              style: textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }
}

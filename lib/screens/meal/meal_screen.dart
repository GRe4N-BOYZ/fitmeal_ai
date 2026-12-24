import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/meal.dart';
import '../../services/food_database.dart';
import '../../services/meal_storage.dart';
import '../../services/pet_growth.dart';
import '../../services/pet_storage.dart';
import '../../services/unit_preset_database.dart';
import 'add_meal_screen.dart';

class MealScreen extends StatefulWidget {
  // テストから基準日を固定できるようにする任意パラメータ（通常時は現在日を使用）
  final DateTime? initialDate;

  // テストからDBを差し込めるようにする任意パラメータ（通常時は画面側でロード）
  final FoodDatabase? foodDatabase;
  final UnitPresetDatabase? unitPresetDatabase;

  const MealScreen({
    super.key,
    this.initialDate,
    this.foodDatabase,
    this.unitPresetDatabase,
  });

  @override
  State<MealScreen> createState() => _MealScreenState();
}

class _MealScreenState extends State<MealScreen> {
  final MealStorage mealStorage = MealStorage();
  final PetStorage petStorage = PetStorage();
  final List<Meal> meals = [];

  // 画面に表示・集計する対象日（時刻は切り捨てて年月日のみで管理する）
  late DateTime selectedDate;

  DateTime get _today => dateOnly(widget.initialDate ?? DateTime.now());

  bool get _isToday => isSameDate(selectedDate, _today);

  List<Meal> get selectedDateMeals => filterMealsByDate(meals, selectedDate);

  @override
  void initState() {
    super.initState();
    selectedDate = _today;
    _loadMeals();
  }

  Future<void> _loadMeals() async {
    final loaded = await mealStorage.loadMeals();

    if (!mounted) {
      return;
    }

    setState(() {
      meals
        ..clear()
        ..addAll(loaded);
    });
  }

  void _moveDate(int days) {
    setState(() {
      // Duration(days:) ではなく年月日を直接加減して、月跨ぎや時刻ズレを防ぐ
      selectedDate = DateTime(
        selectedDate.year,
        selectedDate.month,
        selectedDate.day + days,
      );
    });
  }

  String _formatDate(DateTime date) {
    final formatted = "${date.year}年${date.month}月${date.day}日";
    return _isToday ? "$formatted（今日）" : formatted;
  }

  String _formatQuantity(double quantity) {
    return quantity == quantity.roundToDouble()
        ? quantity.toStringAsFixed(0)
        : quantity.toStringAsFixed(1);
  }

  NutritionSummary get nutritionSummary {
    var summary = const NutritionSummary();

    for (final meal in selectedDateMeals) {
      summary = summary.add(meal);
    }

    return summary;
  }

  @override
  Widget build(BuildContext context) {
    final appBarTitle = _isToday
        ? "今日の食事"
        : "${selectedDate.month}月${selectedDate.day}日の食事";

    return Scaffold(
      appBar: AppBar(
        title: Text(appBarTitle),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Column(
          // 子要素をすべて画面幅いっぱいに広げて、カードが中央に細く浮くのを防ぐ
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildDateSelector(),
            const SizedBox(height: 12),
            _buildNutritionCard(),
            const SizedBox(height: 16),
            for (var i = 0; i < MealType.values.length; i++) ...[
              _buildMealSlot(MealType.values[i]),
              if (i < MealType.values.length - 1) const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }

  /// コンパクトな1行の日付ナビゲーション（前日・日付・翌日）。
  Widget _buildDateSelector() {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardSurface,
        borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        children: [
          IconButton(
            onPressed: () => _moveDate(-1),
            icon: const Icon(Icons.chevron_left),
            tooltip: "前日",
            visualDensity: VisualDensity.compact,
          ),
          Expanded(
            child: Text(
              _formatDate(selectedDate),
              textAlign: TextAlign.center,
              style: textTheme.titleSmall,
            ),
          ),
          IconButton(
            onPressed: () => _moveDate(1),
            icon: const Icon(Icons.chevron_right),
            tooltip: "翌日",
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  /// カロリー強調 + PFC横バー（理想比マーカー付き）の栄養サマリーカード。
  Widget _buildNutritionCard() {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final summary = nutritionSummary;
    final cardTitle = _isToday
        ? "今日の栄養"
        : "${selectedDate.month}月${selectedDate.day}日の栄養";

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              cardTitle,
              style: textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: const BoxDecoration(
                    color: AppColors.calories,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: "カロリー  ",
                        style: textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      TextSpan(
                        text: summary.calories.toStringAsFixed(0),
                        style: textTheme.headlineMedium?.copyWith(
                          color: AppColors.calories,
                        ),
                      ),
                      TextSpan(
                        text: " kcal",
                        style: textTheme.titleMedium?.copyWith(
                          color: AppColors.calories,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _buildPfcBarRow(
              label: "P タンパク質",
              grams: summary.protein,
              actualRatio: summary.proteinRatio,
              idealRatio: idealProteinRatio,
              color: AppColors.protein,
            ),
            const SizedBox(height: 10),
            _buildPfcBarRow(
              label: "F 脂質",
              grams: summary.fat,
              actualRatio: summary.fatRatio,
              idealRatio: idealFatRatio,
              color: AppColors.fat,
            ),
            const SizedBox(height: 10),
            _buildPfcBarRow(
              label: "C 炭水化物",
              grams: summary.carbs,
              actualRatio: summary.carbsRatio,
              idealRatio: idealCarbsRatio,
              color: AppColors.carbs,
            ),
            const SizedBox(height: 10),
            Text(
              "縦線＝理想比（P ${(idealProteinRatio * 100).round()}% / "
              "F ${(idealFatRatio * 100).round()}% / "
              "C ${(idealCarbsRatio * 100).round()}%）",
              textAlign: TextAlign.right,
              style: textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }

  /// PFCの1項目分の横バー。実績割合を固定カラーで塗り、理想比の位置に縦線を表示する。
  Widget _buildPfcBarRow({
    required String label,
    required double grams,
    required double actualRatio,
    required double idealRatio,
    required Color color,
  }) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    final clampedRatio = actualRatio.clamp(0.0, 1.0);
    final actualPercent = (clampedRatio * 100).round();
    final idealPercent = (idealRatio * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: textTheme.titleSmall,
            ),
            const Spacer(),
            Text(
              "${grams.toStringAsFixed(1)} g",
              style: textTheme.titleSmall,
            ),
            const SizedBox(width: 8),
            Text(
              "$actualPercent%（理想$idealPercent%）",
              style: textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 10,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final totalWidth = constraints.maxWidth;
              final fillWidth = totalWidth * clampedRatio;
              final markerLeft = (totalWidth * idealRatio - 1).clamp(
                0.0,
                totalWidth > 2 ? totalWidth - 2 : 0.0,
              );

              return Stack(
                children: [
                  // 背景トラック（固定カラーの薄いトーン）
                  Container(
                    width: totalWidth,
                    height: 10,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  // 実績割合バー
                  if (fillWidth > 0)
                    Container(
                      width: fillWidth,
                      height: 10,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  // 理想比の目安マーカー
                  Positioned(
                    left: markerLeft,
                    top: 0,
                    bottom: 0,
                    child: Container(
                      width: 2,
                      decoration: BoxDecoration(
                        color: colorScheme.onSurface.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  /// 朝食・昼食・夕食・間食の1スロット分。
  /// 見出し・合計カロリー・＋追加ボタン・記録一覧（または空スロット誘導）を全幅で表示する。
  Widget _buildMealSlot(MealType mealType) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    final typeMeals = selectedDateMeals
        .where((meal) => meal.mealType == mealType)
        .toList();
    final slotCalories = typeMeals.fold<double>(
      0,
      (sum, meal) => sum + meal.calories,
    );

    return Card(
      key: Key('meal_slot_${mealType.name}'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
            child: Row(
              children: [
                Text(
                  "${mealType.emoji} ${mealType.label}",
                  style: textTheme.titleMedium,
                ),
                const Spacer(),
                Text(
                  "${slotCalories.toStringAsFixed(0)} kcal",
                  style: textTheme.titleSmall?.copyWith(
                    color: typeMeals.isEmpty
                        ? colorScheme.onSurfaceVariant
                        : AppColors.calories,
                  ),
                ),
                const SizedBox(width: 4),
                TextButton(
                  key: Key('add_meal_${mealType.name}'),
                  onPressed: () => _addMeal(initialMealType: mealType),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text("＋追加"),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (typeMeals.isEmpty)
            InkWell(
              key: Key('empty_slot_${mealType.name}'),
              onTap: () => _addMeal(initialMealType: mealType),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.add_circle_outline,
                      size: 18,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      "タップして追加",
                      style: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            for (var i = 0; i < typeMeals.length; i++) ...[
              _buildMealItemRow(typeMeals[i]),
              if (i < typeMeals.length - 1)
                const Divider(height: 1, indent: 16, endIndent: 16),
            ],
        ],
      ),
    );
  }

  /// スロット内の全幅記録行。左に食品名と量、右にカロリーを表示する。
  Widget _buildMealItemRow(Meal meal) {
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  meal.foodName,
                  style: textTheme.bodyLarge,
                ),
                const SizedBox(height: 2),
                Text(
                  "${_formatQuantity(meal.quantity)} g",
                  style: textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            "${meal.calories.toStringAsFixed(0)} kcal",
            style: textTheme.titleSmall?.copyWith(
              color: AppColors.calories,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _addMeal({required MealType initialMealType}) async {
    final Meal? meal = await Navigator.push<Meal>(
      context,
      MaterialPageRoute(
        builder: (context) => AddMealScreen(
          initialMealType: initialMealType,
          recentMeals: meals,
          foodDatabase: widget.foodDatabase,
          unitPresetDatabase: widget.unitPresetDatabase,
        ),
      ),
    );

    if (meal == null) {
      return;
    }

    setState(() {
      meals.add(meal);
      // 過去日や翌日を表示中に追加した場合でも、登録した記録がすぐ見えるよう対象日を合わせる
      selectedDate = dateOnly(meal.date);
    });

    await mealStorage.saveMeals(meals);

    // 食事追加に合わせて育成状態を更新して保存する。
    // 前回記録から日数が空いていた場合は衰退を反映してから今回の食事を加算する。
    final currentPet = await petStorage.loadPetState();
    final decayedPet = applyDecay(currentPet, meal.date);
    final updatedPet = applyMeal(decayedPet, meal);
    await petStorage.savePetState(updatedPet);
  }
}

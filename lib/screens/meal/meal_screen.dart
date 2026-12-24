import 'package:flutter/material.dart';

import '../../models/meal.dart';
import '../../services/meal_storage.dart';
import '../../services/pet_growth.dart';
import '../../services/pet_storage.dart';
import 'add_meal_screen.dart';

class MealScreen extends StatefulWidget {
  // テストから基準日を固定できるようにする任意パラメータ（通常時は現在日を使用）
  final DateTime? initialDate;

  const MealScreen({
    super.key,
    this.initialDate,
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
        padding: const EdgeInsets.all(16),

        child: Column(
          children: [
            _buildDateSelector(),

            const SizedBox(height: 16),

            _buildNutritionCard(),

            const SizedBox(height: 16),

            _buildMealSection(
              "🍳 朝食",
              "朝食",
            ),

            const SizedBox(height: 16),

            _buildMealSection(
              "🍱 昼食",
              "昼食",
            ),

            const SizedBox(height: 16),

            _buildMealSection(
              "🌙 夕食",
              "夕食",
            ),

            const SizedBox(height: 16),

            _buildMealSection(
              "🍪 間食",
              "間食",
            ),

            const SizedBox(height: 24),

            SizedBox(
              width: double.infinity,

              child: FilledButton.icon(
                onPressed: _addMeal,

                icon: const Icon(Icons.add),

                label: const Text("食事を追加"),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDateSelector() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: [
            IconButton(
              onPressed: () => _moveDate(-1),
              icon: const Icon(Icons.chevron_left),
              tooltip: "前日",
            ),
            Expanded(
              child: Text(
                _formatDate(selectedDate),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            IconButton(
              onPressed: () => _moveDate(1),
              icon: const Icon(Icons.chevron_right),
              tooltip: "翌日",
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNutritionCard() {
    final summary = nutritionSummary;
    final cardTitle = _isToday
        ? "今日の栄養"
        : "${selectedDate.month}月${selectedDate.day}日の栄養";

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            Text(
              cardTitle,

              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 16),

            Text(
              "カロリー  ${summary.calories.toStringAsFixed(0)} kcal",
            ),

            const SizedBox(height: 8),

            Text(
              "P  ${summary.protein.toStringAsFixed(1)} g",
            ),

            Text(
              "F  ${summary.fat.toStringAsFixed(1)} g",
            ),

            Text(
              "C  ${summary.carbs.toStringAsFixed(1)} g",
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMealSection(
    String title,
    String mealType,
  ) {
    final typeMeals = selectedDateMeals
        .where((meal) => meal.type == mealType)
        .toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            Text(
              title,

              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 12),

            if (typeMeals.isEmpty)
              const Text("未登録")

            else
              ...typeMeals.map(
                (meal) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),

                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          meal.foodName,
                        ),
                      ),

                      Text(
                        "${meal.quantity.toStringAsFixed(0)} g",
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _addMeal() async {
    final Meal? meal = await Navigator.push<Meal>(
      context,

      MaterialPageRoute(
        builder: (context) => const AddMealScreen(),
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
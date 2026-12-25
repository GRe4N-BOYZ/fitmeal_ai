import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/chain_preset.dart';
import '../../models/home_dish_preset.dart';
import '../../models/meal.dart';
import '../../models/unit_preset.dart';
import '../../services/chain_preset_database.dart';
import '../../services/food_database.dart';
import '../../services/home_dish_preset_database.dart';
import '../../services/meal_storage.dart';
import '../../services/pet_growth.dart';
import '../../services/pet_storage.dart';
import '../../services/unit_preset_database.dart';
import 'add_meal_screen.dart';
import 'meal_edit_sheet.dart';

class MealScreen extends StatefulWidget {
  // テストから基準日を固定できるようにする任意パラメータ（通常時は現在日を使用）
  final DateTime? initialDate;

  // テストからDBを差し込めるようにする任意パラメータ（通常時は画面側でロード）
  final FoodDatabase? foodDatabase;
  final UnitPresetDatabase? unitPresetDatabase;
  final ChainPresetDatabase? chainPresetDatabase;
  final HomeDishPresetDatabase? homeDishPresetDatabase;

  const MealScreen({
    super.key,
    this.initialDate,
    this.foodDatabase,
    this.unitPresetDatabase,
    this.chainPresetDatabase,
    this.homeDishPresetDatabase,
  });

  @override
  State<MealScreen> createState() => _MealScreenState();
}

class _MealScreenState extends State<MealScreen> {
  final MealStorage mealStorage = MealStorage();
  final PetStorage petStorage = PetStorage();
  final List<Meal> meals = [];

  FoodDatabase? _foodDb;
  UnitPresetDatabase? _unitDb;
  ChainPresetDatabase? _chainDb;
  HomeDishPresetDatabase? _homeDishDb;

  // 画面に表示・集計する対象日（時刻は切り捨てて年月日のみで管理する）
  late DateTime selectedDate;

  DateTime get _today => dateOnly(widget.initialDate ?? DateTime.now());

  bool get _isToday => isSameDate(selectedDate, _today);

  List<Meal> get selectedDateMeals => filterMealsByDate(meals, selectedDate);

  @override
  void initState() {
    super.initState();
    selectedDate = _today;
    _foodDb = widget.foodDatabase;
    _unitDb = widget.unitPresetDatabase;
    _chainDb = widget.chainPresetDatabase;
    _homeDishDb = widget.homeDishPresetDatabase;
    _loadMeals();
    _loadDatabasesIfNeeded();
  }

  Future<void> _loadDatabasesIfNeeded() async {
    if (_foodDb == null) {
      FoodDatabase.load().then((db) {
        if (!mounted) {
          return;
        }
        setState(() {
          _foodDb = db;
        });
      }).catchError((_) {});
    }
    if (_unitDb == null) {
      UnitPresetDatabase.load().then((db) {
        if (!mounted) {
          return;
        }
        setState(() {
          _unitDb = db;
        });
      }).catchError((_) {});
    }
    if (_chainDb == null) {
      ChainPresetDatabase.load().then((db) {
        if (!mounted) {
          return;
        }
        setState(() {
          _chainDb = db;
        });
      }).catchError((_) {});
    }
    if (_homeDishDb == null) {
      HomeDishPresetDatabase.load().then((db) {
        if (!mounted) {
          return;
        }
        setState(() {
          _homeDishDb = db;
        });
      }).catchError((_) {});
    }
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
              _buildMealItemRow(
                typeMeals[i],
                mealType: mealType,
                slotIndex: i,
              ),
              if (i < typeMeals.length - 1)
                const Divider(height: 1, indent: 16, endIndent: 16),
            ],
        ],
      ),
    );
  }

  /// 記録に紐づく外食プリセットを返す（該当しなければ null）。
  ChainPreset? _findChainPresetFor(Meal meal) {
    final foodId = meal.foodId;
    if (foodId == null) {
      return null;
    }
    return _chainDb?.byId(foodId);
  }

  /// 記録に紐づく家庭料理プリセットを返す（該当しなければ null）。
  HomeDishPreset? _findHomeDishPresetFor(Meal meal) {
    final foodId = meal.foodId;
    if (foodId == null) {
      return null;
    }
    return _homeDishDb?.byId(foodId);
  }

  /// 編集シート向けの単位候補を組み立てる（家庭料理・外食プリセット・成分表DBの順に参照）。
  List<UnitOption> _unitOptionsFor(
    Meal meal,
    ChainPreset? chainPreset,
    HomeDishPreset? homeDishPreset,
  ) {
    if (homeDishPreset != null) {
      return [homeDishPreset.unitOption];
    }
    if (chainPreset != null) {
      return [chainPreset.unitOption];
    }
    final foodId = meal.foodId;
    final foodDb = _foodDb;
    final unitDb = _unitDb;
    if (foodId == null || foodDb == null || unitDb == null) {
      return const [];
    }
    final food = foodDb.byId(foodId);
    if (food == null) {
      return const [];
    }
    return unitDb.optionsFor(food);
  }

  /// スロット内の全幅記録行。
  /// タップで編集シートを開き、左スワイプまたは削除ボタンで確認ダイアログ付き削除を行う。
  Widget _buildMealItemRow(
    Meal meal, {
    required MealType mealType,
    required int slotIndex,
  }) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final chainPreset = _findChainPresetFor(meal);
    final homeDishPreset = _findHomeDishPresetFor(meal);
    final isEstimated =
        chainPreset?.estimated == true || homeDishPreset?.estimated == true;
    final quantityLabel =
        (chainPreset != null && !chainPreset.hasServingGrams)
        ? '${_formatQuantity(chainPreset.servingsForQuantity(meal.quantity))} 食分'
        : '${_formatQuantity(meal.quantity)} g';

    return Dismissible(
      key: ObjectKey(meal),
      direction: DismissDirection.endToStart,
      background: Container(
        color: colorScheme.errorContainer,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Icon(
          Icons.delete_outline,
          color: colorScheme.onErrorContainer,
        ),
      ),
      confirmDismiss: (_) => _confirmDeleteMeal(meal),
      onDismissed: (_) => _deleteMealConfirmed(meal),
      child: InkWell(
        key: Key('meal_item_${mealType.name}_$slotIndex'),
        onTap: () => _editMeal(meal),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            meal.foodName,
                            style: textTheme.bodyLarge,
                          ),
                        ),
                        if (isEstimated) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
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
                    const SizedBox(height: 2),
                    Text(
                      quantityLabel,
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                "${meal.calories.toStringAsFixed(0)} kcal",
                style: textTheme.titleSmall?.copyWith(
                  color: AppColors.calories,
                ),
              ),
              IconButton(
                key: Key('delete_meal_${mealType.name}_$slotIndex'),
                onPressed: () => _requestDeleteMeal(meal),
                icon: Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: colorScheme.onSurfaceVariant,
                ),
                tooltip: '削除',
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<bool> _confirmDeleteMeal(Meal meal) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('食事記録を削除'),
          content: Text(
            '「${meal.foodName}」を削除しますか？\n'
            '削除してもキャラクターのレベルや経験値は下がりません。',
          ),
          actions: [
            TextButton(
              key: const Key('cancel_delete_meal_button'),
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('キャンセル'),
            ),
            TextButton(
              key: const Key('confirm_delete_meal_button'),
              onPressed: () => Navigator.pop(dialogContext, true),
              style: TextButton.styleFrom(
                foregroundColor: colorScheme.error,
              ),
              child: const Text('削除する'),
            ),
          ],
        );
      },
    );
    return confirmed == true;
  }

  /// タップした食事記録の編集シートを開き、量・区分・日付の変更または削除を反映する。
  /// 育成パラメータは過去分を巻き戻さず、既存記録の編集による二重加算も行わない。
  Future<void> _editMeal(Meal target) async {
    final index = meals.indexOf(target);
    if (index < 0) {
      return;
    }

    final chainPreset = _findChainPresetFor(target);
    final homeDishPreset = _findHomeDishPresetFor(target);
    final unitOptions = _unitOptionsFor(target, chainPreset, homeDishPreset);
    final amountLevels = _unitDb?.amountLevels.isNotEmpty == true
        ? _unitDb!.amountLevels
        : const [
            AmountLevel(label: '少なめ', factor: 0.7),
            AmountLevel(label: 'ふつう', factor: 1.0),
            AmountLevel(label: '多め', factor: 1.3),
          ];

    final result = await showModalBottomSheet<MealEditResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MealEditSheet(
        initialMeal: target,
        matchedChainPreset: chainPreset,
        isEstimated:
            chainPreset?.estimated == true || homeDishPreset?.estimated == true,
        unitOptions: unitOptions,
        amountLevels: amountLevels,
      ),
    );

    if (!mounted || result == null) {
      return;
    }

    if (result.deleteRequested) {
      await _requestDeleteMeal(target);
      return;
    }

    final updatedMeal = result.updatedMeal;
    if (updatedMeal == null) {
      return;
    }

    final latestIndex = meals.indexOf(target);
    if (latestIndex < 0) {
      return;
    }

    final nextMeals = replaceMealAt(meals, latestIndex, updatedMeal);
    setState(() {
      meals
        ..clear()
        ..addAll(nextMeals);
      // 日付を変更した場合も編集後の記録がすぐ見えるよう対象日を合わせる
      selectedDate = dateOnly(updatedMeal.date);
    });

    await mealStorage.saveMeals(meals);
  }

  /// 削除ボタンまたは編集シートからの削除要求。確認ダイアログを挟んでから削除する。
  Future<void> _requestDeleteMeal(Meal target) async {
    final confirmed = await _confirmDeleteMeal(target);
    if (!confirmed || !mounted) {
      return;
    }
    await _deleteMealConfirmed(target);
  }

  /// 確認済みの食事記録を削除して保存する。
  /// 育成パラメータ（PetStorage）は過去分を巻き戻さない仕様のため更新しない。
  Future<void> _deleteMealConfirmed(Meal target) async {
    final index = meals.indexOf(target);
    if (index < 0) {
      return;
    }

    final nextMeals = removeMealAt(meals, index);
    setState(() {
      meals
        ..clear()
        ..addAll(nextMeals);
    });

    await mealStorage.saveMeals(meals);
  }

  Future<void> _addMeal({required MealType initialMealType}) async {
    final Meal? meal = await Navigator.push<Meal>(
      context,
      MaterialPageRoute(
        builder: (context) => AddMealScreen(
          initialMealType: initialMealType,
          recentMeals: meals,
          foodDatabase: _foodDb,
          unitPresetDatabase: _unitDb,
          chainPresetDatabase: _chainDb,
          homeDishPresetDatabase: _homeDishDb,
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

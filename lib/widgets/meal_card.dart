import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../models/meal.dart';

/// ホーム画面に「今日の食事」の記録状況と合計摂取カロリーを表示するカード。
///
/// 食事区分（朝食・昼食・夕食・間食）ごとの実データから記録済み件数と
/// カロリーを算出して表示する。
class MealCard extends StatelessWidget {
  final List<Meal> todayMeals;

  const MealCard({
    super.key,
    this.todayMeals = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    var totalCalories = 0.0;
    final countsByType = <MealType, int>{};
    final kcalByType = <MealType, double>{};

    for (final meal in todayMeals) {
      totalCalories += meal.calories;
      final type = meal.mealType;
      countsByType[type] = (countsByType[type] ?? 0) + 1;
      kcalByType[type] = (kcalByType[type] ?? 0) + meal.calories;
    }

    return Card(
      key: const Key('home_meal_card'),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppColors.cardSurface,
              AppColors.calories.withValues(alpha: 0.07),
            ],
          ),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.calories.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.restaurant_rounded,
                    size: 20,
                    color: AppColors.calories,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '今日の食事',
                    style: textTheme.titleLarge,
                  ),
                ),
                Text(
                  '${totalCalories.round()} kcal',
                  style: textTheme.titleMedium?.copyWith(
                    color: AppColors.calories,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < MealType.values.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              _buildMealSlotRow(
                context: context,
                type: MealType.values[i],
                count: countsByType[MealType.values[i]] ?? 0,
                kcal: kcalByType[MealType.values[i]] ?? 0,
                colorScheme: colorScheme,
                textTheme: textTheme,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMealSlotRow({
    required BuildContext context,
    required MealType type,
    required int count,
    required double kcal,
    required ColorScheme colorScheme,
    required TextTheme textTheme,
  }) {
    final recorded = count > 0;
    return Row(
      key: Key('home_meal_slot_${type.name}'),
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Text(type.emoji, style: const TextStyle(fontSize: 16)),
            const SizedBox(width: 8),
            Text(type.label, style: textTheme.bodyLarge),
          ],
        ),
        if (recorded)
          Row(
            children: [
              Text(
                '${kcal.round()} kcal',
                style: textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.check_circle_rounded,
                size: 18,
                color: colorScheme.primary,
              ),
            ],
          )
        else
          Text(
            '未記録',
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

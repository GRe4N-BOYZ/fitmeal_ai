import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/services/meal_storage.dart';

void main() {
  group('Meal 編集・削除ヘルパー', () {
    final baseMeal = Meal(
      mealType: MealType.breakfast,
      foodName: 'ごはん',
      quantity: 150,
      foodId: '01088',
      date: DateTime(2026, 4, 15, 7, 30, 15),
      caloriesPer100g: 156,
      proteinPer100g: 2.5,
      fatPer100g: 0.3,
      carbsPer100g: 37.1,
    );

    test('copyWith で量・区分・日付を変更しても 100g あたり栄養素と foodId が維持される', () {
      final newDate = updateMealDatePreservingTime(
        baseMeal.date,
        DateTime(2026, 4, 14),
      );
      final edited = baseMeal.copyWith(
        quantity: 200,
        mealType: MealType.lunch,
        date: newDate,
      );

      expect(edited.quantity, 200);
      expect(edited.mealType, MealType.lunch);
      expect(edited.type, '昼食');
      expect(edited.date, DateTime(2026, 4, 14, 7, 30, 15));
      expect(edited.foodId, '01088');
      expect(edited.foodName, 'ごはん');
      expect(edited.caloriesPer100g, 156);
      expect(edited.calories, closeTo(312, 0.01));
    });

    test('replaceMealAt は元のリストを変更せず該当位置のみ差し替える', () {
      final second = baseMeal.copyWith(foodName: '卵', quantity: 50);
      final original = [baseMeal, second];
      final edited = baseMeal.copyWith(quantity: 250);

      final next = replaceMealAt(original, 0, edited);

      expect(original[0].quantity, 150);
      expect(next.length, 2);
      expect(next[0].quantity, 250);
      expect(next[1].foodName, '卵');

      // 範囲外インデックスでも安全に元と同じ内容のリストを返す
      expect(replaceMealAt(original, -1, edited).length, 2);
      expect(replaceMealAt(original, 5, edited).length, 2);
    });

    test('removeMealAt は元のリストを変更せず該当位置のみ削除する', () {
      final second = baseMeal.copyWith(foodName: '卵', quantity: 50);
      final original = [baseMeal, second];

      final next = removeMealAt(original, 0);

      expect(original.length, 2);
      expect(next.length, 1);
      expect(next.single.foodName, '卵');

      expect(removeMealAt(original, -1).length, 2);
      expect(removeMealAt(original, 5).length, 2);
    });

    test('編集・削除後のリストを MealStorage で既存形式のまま保存・復元できる', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = MealStorage();
      final egg = Meal(
        mealType: MealType.breakfast,
        foodName: '卵',
        quantity: 50,
        foodId: '12004',
        date: DateTime(2026, 4, 15, 7, 35),
        caloriesPer100g: 142,
        proteinPer100g: 12.2,
        fatPer100g: 10.2,
        carbsPer100g: 0.4,
      );

      await storage.saveMeals([baseMeal, egg]);

      final edited = replaceMealAt(
        [baseMeal, egg],
        0,
        baseMeal.copyWith(
          quantity: 195,
          mealType: MealType.dinner,
          date: updateMealDatePreservingTime(
            baseMeal.date,
            DateTime(2026, 4, 16),
          ),
        ),
      );
      final afterDelete = removeMealAt(edited, 1);
      await storage.saveMeals(afterDelete);

      final loaded = await storage.loadMeals();
      expect(loaded.length, 1);
      expect(loaded.single.foodName, 'ごはん');
      expect(loaded.single.quantity, 195);
      expect(loaded.single.mealType, MealType.dinner);
      expect(loaded.single.date, DateTime(2026, 4, 16, 7, 30, 15));
      expect(loaded.single.caloriesPer100g, 156);
    });
  });
}

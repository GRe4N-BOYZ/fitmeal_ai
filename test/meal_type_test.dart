import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/models/meal.dart';

void main() {
  group('inferMealType（時刻からの食事区分自動判定）', () {
    test('5:00〜9:59 は朝食と判定される', () {
      expect(inferMealType(DateTime(2026, 4, 15, 5, 0)), MealType.breakfast);
      expect(inferMealType(DateTime(2026, 4, 15, 7, 30)), MealType.breakfast);
      expect(inferMealType(DateTime(2026, 4, 15, 9, 59)), MealType.breakfast);
    });

    test('10:00〜14:59 は昼食と判定される', () {
      expect(inferMealType(DateTime(2026, 4, 15, 10, 0)), MealType.lunch);
      expect(inferMealType(DateTime(2026, 4, 15, 12, 30)), MealType.lunch);
      expect(inferMealType(DateTime(2026, 4, 15, 14, 59)), MealType.lunch);
    });

    test('15:00〜21:59 は夕食と判定される', () {
      expect(inferMealType(DateTime(2026, 4, 15, 15, 0)), MealType.dinner);
      expect(inferMealType(DateTime(2026, 4, 15, 19, 0)), MealType.dinner);
      expect(inferMealType(DateTime(2026, 4, 15, 21, 59)), MealType.dinner);
    });

    test('22:00〜4:59 は間食と判定される', () {
      expect(inferMealType(DateTime(2026, 4, 15, 22, 0)), MealType.snack);
      expect(inferMealType(DateTime(2026, 4, 15, 23, 59)), MealType.snack);
      expect(inferMealType(DateTime(2026, 4, 15, 0, 0)), MealType.snack);
      expect(inferMealType(DateTime(2026, 4, 15, 4, 59)), MealType.snack);
    });
  });

  group('Meal の MealType 対応と後方互換', () {
    test('mealType を指定して toMap / fromMap が往復できる', () {
      final meal = Meal(
        mealType: MealType.dinner,
        foodName: '焼き鮭',
        quantity: 100,
        foodId: '10142',
        date: DateTime(2026, 4, 15, 19, 30),
        caloriesPer100g: 133,
        proteinPer100g: 22.3,
        fatPer100g: 4.1,
        carbsPer100g: 0.1,
      );

      final map = meal.toMap();
      expect(map['mealType'], 'dinner');
      expect(map['type'], '夕食');

      final restored = Meal.fromMap(map);
      expect(restored.mealType, MealType.dinner);
      expect(restored.type, '夕食');
    });

    test('区分キーのない既存データは記録時刻から自動判定される', () {
      final morningMap = <String, dynamic>{
        'foodName': 'バナナ',
        'quantity': 100,
        'date': DateTime(2026, 4, 15, 8, 15).toIso8601String(),
        'caloriesPer100g': 93,
        'proteinPer100g': 1.1,
        'fatPer100g': 0.2,
        'carbsPer100g': 22.5,
      };
      final lateNightMap = <String, dynamic>{
        'type': '',
        'foodName': 'ヨーグルト',
        'quantity': 100,
        'date': DateTime(2026, 4, 15, 23, 10).toIso8601String(),
        'caloriesPer100g': 56,
        'proteinPer100g': 3.6,
        'fatPer100g': 3.0,
        'carbsPer100g': 4.9,
      };

      expect(Meal.fromMap(morningMap).mealType, MealType.breakfast);
      expect(Meal.fromMap(lateNightMap).mealType, MealType.snack);
    });

    test('旧形式の日本語 type のみあるデータも MealType に変換される', () {
      final legacyMap = <String, dynamic>{
        'type': '間食',
        'foodName': 'アーモンド',
        'quantity': 20,
        // 時刻は昼食帯だが、明示された旧 type「間食」を優先する
        'date': DateTime(2026, 4, 15, 12, 0).toIso8601String(),
        'caloriesPer100g': 600,
        'proteinPer100g': 20.0,
        'fatPer100g': 50.0,
        'carbsPer100g': 20.0,
      };

      final restored = Meal.fromMap(legacyMap);
      expect(restored.mealType, MealType.snack);
      expect(restored.type, '間食');
    });
  });

  group('extractRecentUniqueMeals（履歴からの重複除去）', () {
    Meal makeMeal(String name, DateTime date) => Meal(
      mealType: MealType.lunch,
      foodName: name,
      quantity: 100,
      date: date,
      caloriesPer100g: 100,
      proteinPer100g: 10,
      fatPer100g: 2,
      carbsPer100g: 10,
    );

    test('食品名で重複を除き新しい順で最大8件を返す', () {
      final base = DateTime(2026, 4, 15, 8, 0);
      final meals = [
        makeMeal('ごはん', base),
        makeMeal('卵', base.add(const Duration(hours: 1))),
        makeMeal('ごはん', base.add(const Duration(hours: 5))),
        makeMeal('鶏むね肉', base.add(const Duration(hours: 6))),
        makeMeal('納豆', base.add(const Duration(hours: 7))),
        makeMeal('バナナ', base.add(const Duration(hours: 8))),
        makeMeal('食パン', base.add(const Duration(hours: 9))),
        makeMeal('ヨーグルト', base.add(const Duration(hours: 10))),
        makeMeal('焼き鮭', base.add(const Duration(hours: 11))),
        makeMeal('豆腐', base.add(const Duration(hours: 12))),
        makeMeal('みそ汁', base.add(const Duration(hours: 13))),
      ];

      final recent = extractRecentUniqueMeals(meals);
      expect(recent.length, 8);
      expect(recent.map((m) => m.foodName).toList(), [
        'みそ汁',
        '豆腐',
        '焼き鮭',
        'ヨーグルト',
        '食パン',
        'バナナ',
        '納豆',
        '鶏むね肉',
      ]);
    });

    test('重複した食品は最新の記録位置に1件だけ残る', () {
      final base = DateTime(2026, 4, 15, 8, 0);
      final meals = [
        makeMeal('ごはん', base),
        makeMeal('卵', base.add(const Duration(hours: 1))),
        makeMeal('ごはん', base.add(const Duration(hours: 2))),
      ];

      final recent = extractRecentUniqueMeals(meals);
      expect(recent.map((m) => m.foodName).toList(), ['ごはん', '卵']);
    });
  });

  group('NutritionSummary の PFC 比率計算', () {
    test('P/F/C のエネルギー比を正しく計算する', () {
      // P20g(80kcal) + F10g(90kcal) + C57.5g(230kcal) = 400kcal -> 20% / 22.5% / 57.5%
      const summary = NutritionSummary(
        calories: 400,
        protein: 20,
        fat: 10,
        carbs: 57.5,
      );

      expect(summary.proteinRatio, closeTo(0.20, 1e-9));
      expect(summary.fatRatio, closeTo(0.225, 1e-9));
      expect(summary.carbsRatio, closeTo(0.575, 1e-9));
    });

    test('未記録（0g）のときはすべて 0.0 を返す', () {
      const summary = NutritionSummary();
      expect(summary.proteinRatio, 0.0);
      expect(summary.fatRatio, 0.0);
      expect(summary.carbsRatio, 0.0);
    });
  });
}

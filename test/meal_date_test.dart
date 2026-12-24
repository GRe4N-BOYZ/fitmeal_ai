import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/models/meal.dart';

void main() {
  test('Meal の date を含む toMap / fromMap が往復できる', () {
    final recordedAt = DateTime(2026, 4, 15, 12, 30, 45);
    final meal = Meal(
      type: '昼食',
      foodName: '鶏むね肉',
      quantity: 150,
      foodId: '11220',
      date: recordedAt,
      caloriesPer100g: 105,
      proteinPer100g: 23.3,
      fatPer100g: 1.9,
      carbsPer100g: 0.1,
    );

    final map = meal.toMap();
    expect(map['date'], recordedAt.toIso8601String());

    final restored = Meal.fromMap(map);
    expect(restored.date, recordedAt);
    expect(restored.foodName, '鶏むね肉');
    expect(restored.quantity, 150);
  });

  test('date キーのない旧データを読み込むと今日の日付で補完される', () {
    final now = DateTime.now();
    final legacyMap = <String, dynamic>{
      'type': '朝食',
      'foodName': 'ごはん',
      'quantity': 150,
      'foodId': '01088',
      'caloriesPer100g': 156,
      'proteinPer100g': 2.5,
      'fatPer100g': 0.3,
      'carbsPer100g': 37.1,
    };

    final restored = Meal.fromMap(legacyMap);
    expect(isSameDate(restored.date, now), isTrue);
    expect(restored.foodName, 'ごはん');
  });

  test('filterMealsByDate で指定日だけの食事が絞り込まれる', () {
    final meals = [
      Meal(
        type: '朝食',
        foodName: '前日のごはん',
        quantity: 150,
        date: DateTime(2026, 4, 14, 8, 0),
        caloriesPer100g: 156,
        proteinPer100g: 2.5,
        fatPer100g: 0.3,
        carbsPer100g: 37.1,
      ),
      Meal(
        type: '朝食',
        foodName: '当日の卵',
        quantity: 50,
        date: DateTime(2026, 4, 15, 7, 30),
        caloriesPer100g: 142,
        proteinPer100g: 12.2,
        fatPer100g: 10.2,
        carbsPer100g: 0.4,
      ),
      Meal(
        type: '夕食',
        foodName: '当日の鶏むね肉',
        quantity: 200,
        date: DateTime(2026, 4, 15, 20, 15),
        caloriesPer100g: 105,
        proteinPer100g: 23.3,
        fatPer100g: 1.9,
        carbsPer100g: 0.1,
      ),
      Meal(
        type: '朝食',
        foodName: '翌日の食パン',
        quantity: 60,
        date: DateTime(2026, 4, 16, 8, 0),
        caloriesPer100g: 248,
        proteinPer100g: 8.9,
        fatPer100g: 4.1,
        carbsPer100g: 46.4,
      ),
    ];

    final filtered = filterMealsByDate(meals, DateTime(2026, 4, 15));
    expect(filtered.length, 2);
    expect(filtered.map((m) => m.foodName).toList(), [
      '当日の卵',
      '当日の鶏むね肉',
    ]);
  });
}

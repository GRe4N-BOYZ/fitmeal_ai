import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/services/food_database.dart';

void main() {
  final db = FoodDatabase.parse(
    File('assets/foods.json').readAsStringSync(),
  );

  test('全2,538食品が読み込める', () {
    expect(db.foods.length, 2538);
  });

  test('「むね」検索で皮なし鶏むね（主品目）が上位に来る', () {
    final hits = db.search('むね');
    expect(hits, isNotEmpty);
    final chicken = hits.where((f) => f.id == '11220').toList();
    expect(chicken, isNotEmpty);
    expect(chicken.first.kcal, 105);
    expect(chicken.first.protein, 23.3);
  });

  test('同義語「鶏むね肉」でも検索できる', () {
    final hits = db.search('鶏むね肉');
    expect(hits.any((f) => f.id == '11220'), isTrue);
  });

  test('150g換算が正しい（鶏むね皮なし）', () {
    final food = db.byId('11220')!;
    final n = food.scale(150);
    expect(n.kcal, closeTo(157.5, 0.01));
    expect(n.protein, closeTo(34.95, 0.01));
    expect(n.fat, closeTo(2.85, 0.01));
  });

  test('Meal の toMap / fromMap が往復できる', () {
    const meal = Meal(
      type: '昼食',
      foodName: 'にわとり むね 皮なし 生',
      quantity: 150,
      foodId: '11220',
      caloriesPer100g: 105,
      proteinPer100g: 23.3,
      fatPer100g: 1.9,
      carbsPer100g: 0.1,
    );
    final restored = Meal.fromMap(meal.toMap());
    expect(restored.foodId, '11220');
    expect(restored.calories, closeTo(157.5, 0.01));
  });
}

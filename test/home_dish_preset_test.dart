import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/services/home_dish_preset_database.dart';

void main() {
  final db = HomeDishPresetDatabase.parse(
    File('assets/home_dish_presets.json').readAsStringSync(),
  );

  group('HomeDishPresetDatabase', () {
    test('全35品が読み込め、全品に1人前重量と推定フラグが保持されている', () {
      expect(db.items.length, 35);
      for (final item in db.items) {
        expect(item.id, startsWith('home_dish:'));
        expect(item.name, isNotEmpty);
        expect(item.calories, greaterThan(0));
        expect(item.servingGrams, greaterThan(0));
        expect(item.estimated, isTrue);
        expect(item.estimateNote, contains('推定'));
        expect(item.source, '推定');
      }
    });

    test('料理名（キムチ鍋・カレー・味噌汁など）や表記ゆれで検索できる', () {
      final kimchi = db.search('キムチ鍋');
      expect(kimchi.length, 1);
      expect(kimchi.single.name, 'キムチ鍋（1人前）');

      final curry = db.search('カレー');
      expect(curry.length, 1);
      expect(curry.single.name, 'カレーライス');

      final miso = db.search('味噌汁');
      expect(miso.length, 1);
      expect(miso.single.name, '味噌汁');

      // ひらがな・表記ゆれでも検索できる
      expect(db.search('みそ汁').single.name, '味噌汁');
      expect(db.search('からあげ').single.name, '唐揚げ（1人前）');
      expect(db.search('ぎょうざ').single.name, '餃子（6個）');
      expect(db.search('なべ').length, 2);

      // 空クエリは空リスト
      expect(db.search('   '), isEmpty);
    });

    test('ID からプリセットを取得できる', () {
      final found = db.byId('home_dish:キムチ鍋（1人前）');
      expect(found, isNotNull);
      expect(found!.calories, 450);
      expect(db.byId('home_dish:存在しない料理'), isNull);
    });

    test('1人前単位と量感（少なめ/ふつう/多め）で100g換算から元の栄養素を再現できる', () {
      final kimchi = db.search('キムチ鍋').single;
      expect(kimchi.unitOption.unit, '1人前');
      expect(kimchi.unitOption.grams, 450);

      // ふつう（1.0）
      final normalMeal = Meal(
        mealType: MealType.dinner,
        foodName: kimchi.name,
        quantity: kimchi.quantityForServings(1.0),
        foodId: kimchi.id,
        date: DateTime(2026, 5, 1, 19, 0),
        caloriesPer100g: kimchi.caloriesPer100g,
        proteinPer100g: kimchi.proteinPer100g,
        fatPer100g: kimchi.fatPer100g,
        carbsPer100g: kimchi.carbsPer100g,
      );
      expect(normalMeal.quantity, 450);
      expect(normalMeal.calories, closeTo(450, 0.1));
      expect(normalMeal.protein, closeTo(25, 0.1));
      expect(normalMeal.fat, closeTo(20, 0.1));
      expect(normalMeal.carbs, closeTo(42, 0.1));

      // 少なめ（0.7）
      final lightQty = kimchi.quantityForServings(0.7);
      expect(lightQty, 315);
      final lightMeal = normalMeal.copyWith(quantity: lightQty);
      expect(lightMeal.calories, closeTo(450 * 0.7, 0.1));

      // 多め（1.3）
      final heavyQty = kimchi.quantityForServings(1.3);
      expect(heavyQty, 585);
      final heavyMeal = normalMeal.copyWith(quantity: heavyQty);
      expect(heavyMeal.calories, closeTo(450 * 1.3, 0.1));
    });
  });
}

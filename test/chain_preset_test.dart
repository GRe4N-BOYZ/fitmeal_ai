import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/services/chain_preset_database.dart';

void main() {
  final db = ChainPresetDatabase.parse(
    File('assets/chain_presets.json').readAsStringSync(),
  );

  group('ChainPresetDatabase', () {
    test('全34品が読み込め、全品目に出典URLが保持されている', () {
      expect(db.items.length, 34);
      for (final item in db.items) {
        expect(item.id, isNotEmpty);
        expect(item.name, isNotEmpty);
        expect(item.source, startsWith('http'));
        expect(item.calories, greaterThan(0));
      }
    });

    test('5つの外食チェーンが収録され、代表メニューを1品ずつ取得できる', () {
      expect(db.chainNames, [
        'マクドナルド',
        'ケンタッキーフライドチキン',
        '吉野家',
        'すき家',
        'サイゼリヤ',
      ]);
      expect(db.representativeItems.length, 5);
    });

    test('チェーン名や略称（ケンタッキー・マック・サイゼ・KFC等）で検索できる', () {
      final macHits = db.search('マック');
      expect(macHits.length, 8);
      expect(macHits.every((i) => i.chainName == 'マクドナルド'), isTrue);

      final macPotato = db.search('マック ポテト');
      expect(macPotato.length, 1);
      expect(macPotato.single.name, 'マクドナルド マックフライポテトM');

      final kfcHits = db.search('ケンタッキー');
      expect(kfcHits.length, 7);
      expect(kfcHits.every((i) => i.chainName == 'ケンタッキーフライドチキン'), isTrue);

      final kfcAliasHits = db.search('KFC');
      expect(kfcAliasHits.length, 7);

      final saizeHits = db.search('サイゼ');
      expect(saizeHits.length, 8);
      expect(saizeHits.every((i) => i.chainName == 'サイゼリヤ'), isTrue);

      final saizeTypoHits = db.search('サイゼリア ドリア');
      expect(saizeTypoHits.length, 1);
      expect(saizeTypoHits.single.name, 'サイゼリヤ ミラノ風ドリア');
    });

    test('推定値の品目（サイゼリヤ）に estimated=true と estimateNote が保持される', () {
      final saizeItems = db.byChain('サイゼリヤ');
      expect(saizeItems, isNotEmpty);
      for (final item in saizeItems) {
        expect(item.estimated, isTrue);
        expect(item.estimateNote, isNotNull);
        expect(item.estimateNote, contains('推定'));
      }

      final macItems = db.byChain('マクドナルド');
      expect(macItems.every((i) => !i.estimated), isTrue);
    });

    test('重量あり品目（ケンタッキー）は100g換算と1食分グラムから元の栄養素を復元できる', () {
      final chicken = db.search('オリジナルチキン1ピース').single;
      expect(chicken.hasServingGrams, isTrue);
      expect(chicken.servingGrams, 87);

      final meal = Meal(
        mealType: MealType.lunch,
        foodName: chicken.name,
        quantity: chicken.quantityForServings(1.0),
        foodId: chicken.id,
        date: DateTime(2026, 5, 1, 12, 0),
        caloriesPer100g: chicken.caloriesPer100g,
        proteinPer100g: chicken.proteinPer100g,
        fatPer100g: chicken.fatPer100g,
        carbsPer100g: chicken.carbsPer100g,
      );

      expect(meal.quantity, 87);
      expect(meal.calories, closeTo(218, 0.05));
      expect(meal.protein, closeTo(16.5, 0.05));
      expect(meal.fat, closeTo(12.8, 0.05));
      expect(meal.carbs, closeTo(9.1, 0.05));
    });

    test('重量なし品目（マクドナルド等）は1食分=基準量100で量感換算しても無誤差で計算できる', () {
      final bigMac = db.search('ビッグマック').single;
      expect(bigMac.hasServingGrams, isFalse);

      final normalMeal = Meal(
        mealType: MealType.lunch,
        foodName: bigMac.name,
        quantity: bigMac.quantityForServings(1.0),
        foodId: bigMac.id,
        date: DateTime(2026, 5, 1, 12, 0),
        caloriesPer100g: bigMac.caloriesPer100g,
        proteinPer100g: bigMac.proteinPer100g,
        fatPer100g: bigMac.fatPer100g,
        carbsPer100g: bigMac.carbsPer100g,
      );
      expect(normalMeal.quantity, 100);
      expect(normalMeal.calories, closeTo(525, 0.01));
      expect(normalMeal.protein, closeTo(26.1, 0.01));

      // 量感「少なめ（0.7食分）」で正確に0.7倍になること
      final lightMeal = Meal(
        mealType: MealType.lunch,
        foodName: bigMac.name,
        quantity: bigMac.quantityForServings(0.7),
        foodId: bigMac.id,
        date: DateTime(2026, 5, 1, 12, 0),
        caloriesPer100g: bigMac.caloriesPer100g,
        proteinPer100g: bigMac.proteinPer100g,
        fatPer100g: bigMac.fatPer100g,
        carbsPer100g: bigMac.carbsPer100g,
      );
      expect(lightMeal.quantity, 70);
      expect(lightMeal.calories, closeTo(525 * 0.7, 0.01));
      expect(bigMac.servingsForQuantity(lightMeal.quantity), closeTo(0.7, 0.01));
    });
  });
}

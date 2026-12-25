import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/models/custom_food.dart';
import 'package:fitmeal_ai/services/custom_food_storage.dart';

void main() {
  group('CustomFood モデルと換算ロジック', () {
    test('convertServingToPer100g で1食分あたりの栄養素を100gあたりへ換算できる', () {
      // 1食30gあたり 120kcal / P24g / F1.5g / C2.5g
      expect(
        convertServingToPer100g(value: 120, servingGrams: 30),
        400.0,
      );
      expect(
        convertServingToPer100g(value: 24, servingGrams: 30),
        80.0,
      );
      expect(
        convertServingToPer100g(value: 1.5, servingGrams: 30),
        5.0,
      );
      expect(
        convertServingToPer100g(value: 2.5, servingGrams: 30),
        8.33,
      );
    });

    test('convertServingToPer100g は servingGrams <= 0 で ArgumentError を投げる', () {
      expect(
        () => convertServingToPer100g(value: 100, servingGrams: 0),
        throwsArgumentError,
      );
      expect(
        () => convertServingToPer100g(value: 100, servingGrams: -10),
        throwsArgumentError,
      );
    });

    test('CustomFood.fromServing で1食分入力から100gあたり保存モデルを生成し、戻し計算も一致する', () {
      final protein = CustomFood.fromServing(
        id: 'custom_1',
        name: 'マイホエイプロテイン',
        servingGrams: 30,
        caloriesPerServing: 117,
        proteinPerServing: 21,
        fatPerServing: 1.8,
        carbsPerServing: 4.2,
        barcode: '4901234-567890',
        servingLabel: '1杯',
      );

      expect(protein.caloriesPer100g, 390.0);
      expect(protein.proteinPer100g, 70.0);
      expect(protein.fatPer100g, 6.0);
      expect(protein.carbsPer100g, 14.0);
      expect(protein.barcode, '4901234567890');
      expect(protein.servingGrams, 30);

      // 単位プリセットとして使える
      final option = protein.unitOption;
      expect(option, isNotNull);
      expect(option!.unit, '1杯');
      expect(option.grams, 30);

      // Food に変換して 30g スケールすると元の1食分と一致する
      final scaled = protein.toFood().scale(30);
      expect(scaled.kcal, closeTo(117, 0.01));
      expect(scaled.protein, closeTo(21, 0.01));
      expect(scaled.fat, closeTo(1.8, 0.01));
      expect(scaled.carbs, closeTo(4.2, 0.01));
    });

    test('toMap / fromMap で全フィールドが往復できる', () {
      const original = CustomFood(
        id: 'custom_42',
        name: 'オイコス プレーン無糖',
        caloriesPer100g: 63.72,
        proteinPer100g: 10.62,
        fatPer100g: 0.0,
        carbsPer100g: 4.6,
        barcode: '4902720123456',
        servingGrams: 113,
        servingLabel: '1個',
      );

      final restored = CustomFood.fromMap(original.toMap());
      expect(restored.id, original.id);
      expect(restored.name, original.name);
      expect(restored.caloriesPer100g, original.caloriesPer100g);
      expect(restored.proteinPer100g, original.proteinPer100g);
      expect(restored.fatPer100g, original.fatPer100g);
      expect(restored.carbsPer100g, original.carbsPer100g);
      expect(restored.barcode, original.barcode);
      expect(restored.servingGrams, original.servingGrams);
      expect(restored.servingLabel, original.servingLabel);
      expect(restored.isPreset, isFalse);
    });

    test('定番商品プリセット（ホエイプロテイン、サラダチキン、ギリシャヨーグルト等）が定義されている', () {
      final names = defaultProductPresets.map((p) => p.name).toList();
      expect(names, contains('ホエイプロテイン'));
      expect(names, contains('サラダチキン'));
      expect(names, contains('ギリシャヨーグルト（無糖）'));
      for (final preset in defaultProductPresets) {
        expect(preset.isPreset, isTrue);
        expect(preset.caloriesPer100g, greaterThan(0));
        expect(preset.unitOption, isNotNull);
      }
    });

    test('searchCustomFoods で食品名とバーコードから検索できる', () {
      const foods = [
        CustomFood(
          id: 'c1',
          name: 'ザバス ホエイプロテイン100',
          caloriesPer100g: 390,
          proteinPer100g: 71.4,
          fatPer100g: 5.4,
          carbsPer100g: 13.9,
          barcode: '4902777302102',
        ),
        CustomFood(
          id: 'c2',
          name: 'コンビニ サラダチキン プレーン',
          caloriesPer100g: 105,
          proteinPer100g: 23.0,
          fatPer100g: 1.2,
          carbsPer100g: 0.5,
        ),
      ];

      expect(searchCustomFoods(foods, 'プロテイン').length, 1);
      expect(searchCustomFoods(foods, 'ザバス 100').first.id, 'c1');
      expect(searchCustomFoods(foods, '4902777302102').first.id, 'c1');
      expect(searchCustomFoods(foods, '   '), isEmpty);
    });
  });

  group('CustomFoodStorage 保存・読込・バーコード検索', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('保存・読込・バーコード検索・削除ができる', () async {
      final storage = CustomFoodStorage();
      expect(await storage.loadCustomFoods(), isEmpty);

      const food1 = CustomFood(
        id: 'custom_1',
        name: 'ホエイプロテイン ココア',
        caloriesPer100g: 395,
        proteinPer100g: 72,
        fatPer100g: 6,
        carbsPer100g: 13,
        barcode: '4902777302102',
        servingGrams: 28,
      );
      const food2 = CustomFood(
        id: 'custom_2',
        name: 'プロテインバー チョコ',
        caloriesPer100g: 460,
        proteinPer100g: 38,
        fatPer100g: 21,
        carbsPer100g: 29,
        servingGrams: 40,
      );

      await storage.upsertCustomFood(food1);
      await storage.upsertCustomFood(food2);

      final loaded = await storage.loadCustomFoods();
      expect(loaded.length, 2);
      expect(loaded.first.id, 'custom_2');

      final matched = await storage.findByBarcode('4902777302102');
      expect(matched, isNotNull);
      expect(matched!.name, 'ホエイプロテイン ココア');
      expect(await storage.findByBarcode('9999999999999'), isNull);

      // 同じバーコードで再登録すると重複せず更新される
      const updatedFood1 = CustomFood(
        id: 'custom_3',
        name: 'ホエイプロテイン リッチショコラ',
        caloriesPer100g: 398,
        proteinPer100g: 73,
        fatPer100g: 5.8,
        carbsPer100g: 12.5,
        barcode: '4902777302102',
        servingGrams: 28,
      );
      await storage.upsertCustomFood(updatedFood1);
      final afterUpsert = await storage.loadCustomFoods();
      expect(afterUpsert.length, 2);
      expect(
        (await storage.findByBarcode('4902777302102'))!.name,
        'ホエイプロテイン リッチショコラ',
      );

      await storage.deleteCustomFood('custom_2');
      expect((await storage.loadCustomFoods()).length, 1);

      await storage.clearCustomFoods();
      expect(await storage.loadCustomFoods(), isEmpty);
    });
  });
}

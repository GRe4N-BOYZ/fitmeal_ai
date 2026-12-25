import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/models/custom_food.dart';
import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/services/custom_food_storage.dart';
import 'package:fitmeal_ai/services/meal_storage.dart';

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

    test('convertPer100gToServing で100gあたりを1食分あたりへ換算でき、往復も一致する', () {
      // ミセルミックスプロテイン（1食40g、100gあたり 352.5kcal / P56 / F2 / C30.25）
      expect(
        convertPer100gToServing(valuePer100g: 352.5, servingGrams: 40),
        141.0,
      );
      expect(
        convertPer100gToServing(valuePer100g: 56.0, servingGrams: 40),
        22.4,
      );
      expect(
        convertPer100gToServing(valuePer100g: 2.0, servingGrams: 40),
        0.8,
      );
      expect(
        convertPer100gToServing(valuePer100g: 30.25, servingGrams: 40),
        12.1,
      );

      // 100gへ戻しても元の値と一致する
      expect(convertServingToPer100g(value: 141.0, servingGrams: 40), 352.5);
      expect(convertServingToPer100g(value: 22.4, servingGrams: 40), 56.0);
      expect(convertServingToPer100g(value: 0.8, servingGrams: 40), 2.0);
      expect(convertServingToPer100g(value: 12.1, servingGrams: 40), 30.25);

      expect(
        () => convertPer100gToServing(valuePer100g: 100, servingGrams: 0),
        throwsArgumentError,
      );
    });

    test('validatePer100gNutrition は正常範囲・境界値では警告を出さず、異常値で警告を返す', () {
      // 正常なプロテイン（P+F+C = 88.25g <= 100g、352.5kcal <= 900kcal）
      expect(
        validatePer100gNutrition(
          caloriesPer100g: 352.5,
          proteinPer100g: 56.0,
          fatPer100g: 2.0,
          carbsPer100g: 30.25,
        ),
        isEmpty,
      );

      // 境界値（純粋な油: 900kcal / F100g）は警告しない
      expect(
        validatePer100gNutrition(
          caloriesPer100g: 900.0,
          proteinPer100g: 0.0,
          fatPer100g: 100.0,
          carbsPer100g: 0.0,
        ),
        isEmpty,
      );

      // 二重換算の症状相当（881.25kcal / P140 / F5 / C75.75 → P+F+C = 220.75g > 100g）
      final macroWarnings = validatePer100gNutrition(
        caloriesPer100g: 881.25,
        proteinPer100g: 140.0,
        fatPer100g: 5.0,
        carbsPer100g: 75.75,
      );
      expect(macroWarnings.length, 1);
      expect(macroWarnings.first, contains('100g超'));

      // カロリー900kcal超のみ
      final kcalWarnings = validatePer100gNutrition(
        caloriesPer100g: 950.0,
        proteinPer100g: 0.0,
        fatPer100g: 100.0,
        carbsPer100g: 0.0,
      );
      expect(kcalWarnings.length, 1);
      expect(kcalWarnings.first, contains('900kcal超'));

      // 両方超過
      final bothWarnings = validatePer100gNutrition(
        caloriesPer100g: 950.0,
        proteinPer100g: 60.0,
        fatPer100g: 30.0,
        carbsPer100g: 20.0,
      );
      expect(bothWarnings.length, 2);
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
      expect(restored.category, CustomFoodCategory.product);
      expect(restored.isEstimated, isFalse);
      expect(restored.estimateNote, isNull);
    });

    test('カテゴリ・推定フラグ・推定メモの往復と旧形式JSONの後方互換読み込みができる', () {
      // 新フィールド付きの推定プリセット
      final estimated = CustomFood.fromServing(
        id: 'custom_est_1',
        name: 'カルボナーラ',
        servingGrams: 350,
        caloriesPerServing: 700,
        proteinPerServing: 24.5,
        fatPerServing: 28.0,
        carbsPerServing: 84.0,
        servingLabel: '1人前',
        category: CustomFoodCategory.eatingOut,
        isEstimated: true,
        estimateNote: 'ローカル推定（テンプレート）',
      );

      final restored = CustomFood.fromMap(estimated.toMap());
      expect(restored.category, CustomFoodCategory.eatingOut);
      expect(restored.isEstimated, isTrue);
      expect(restored.estimateNote, 'ローカル推定（テンプレート）');
      expect(restored.caloriesPer100g, 200.0);

      // 旧バージョン保存形式（category / isEstimated / estimateNote キーなし）
      final legacy = CustomFood.fromMap(const {
        'id': 'custom_legacy',
        'name': '旧データ食品',
        'caloriesPer100g': 250,
        'proteinPer100g': 20,
        'fatPer100g': 5,
        'carbsPer100g': 30,
        'barcode': null,
        'servingGrams': 100,
        'servingLabel': '1食分',
      });
      expect(legacy.category, CustomFoodCategory.product);
      expect(legacy.isEstimated, isFalse);
      expect(legacy.estimateNote, isNull);

      // upsertCustomFoodInList でもカテゴリ・推定フラグが維持される
      final upserted = upsertCustomFoodInList(const [], estimated);
      expect(upserted.single.category, CustomFoodCategory.eatingOut);
      expect(upserted.single.isEstimated, isTrue);
      expect(upserted.single.estimateNote, 'ローカル推定（テンプレート）');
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

    test('バーコード紐付け済みのカスタム食品を削除するとバーコード検索で見つからなくなる', () async {
      final storage = CustomFoodStorage();
      const food = CustomFood(
        id: 'custom_bc',
        name: 'オイコス プレーン',
        caloriesPer100g: 64,
        proteinPer100g: 10.6,
        fatPer100g: 0,
        carbsPer100g: 4.6,
        barcode: '4902720123456',
        servingGrams: 113,
      );

      await storage.upsertCustomFood(food);
      expect(await storage.findByBarcode('4902720123456'), isNotNull);

      await storage.deleteCustomFood('custom_bc');
      expect(await storage.findByBarcode('4902720123456'), isNull);
      expect(await storage.loadCustomFoods(), isEmpty);
    });

    test('既に食事記録へ使われたカスタム食品を削除しても過去の食事記録は壊れない', () async {
      final customStorage = CustomFoodStorage();
      final mealStorage = MealStorage();

      const food = CustomFood(
        id: 'custom_used',
        name: 'マイホエイプロテイン',
        caloriesPer100g: 400,
        proteinPer100g: 75,
        fatPer100g: 6,
        carbsPer100g: 12,
        barcode: '4901111222233',
        servingGrams: 30,
        servingLabel: '1杯',
      );
      await customStorage.upsertCustomFood(food);

      final recordedMeal = Meal(
        mealType: MealType.snack,
        foodName: food.name,
        quantity: 30,
        foodId: food.id,
        date: DateTime(2026, 5, 1, 16, 0),
        caloriesPer100g: food.caloriesPer100g,
        proteinPer100g: food.proteinPer100g,
        fatPer100g: food.fatPer100g,
        carbsPer100g: food.carbsPer100g,
      );
      await mealStorage.saveMeals([recordedMeal]);

      // カスタム食品を削除しても MealStorage の過去記録はそのまま残る
      await customStorage.deleteCustomFood(food.id);
      expect(await customStorage.loadCustomFoods(), isEmpty);

      final loadedMeals = await mealStorage.loadMeals();
      expect(loadedMeals.length, 1);
      final restored = loadedMeals.first;
      expect(restored.foodName, 'マイホエイプロテイン');
      expect(restored.foodId, 'custom_used');
      expect(restored.quantity, 30);
      expect(restored.calories, closeTo(120.0, 0.01));
      expect(restored.protein, closeTo(22.5, 0.01));
      expect(restored.fat, closeTo(1.8, 0.01));
      expect(restored.carbs, closeTo(3.6, 0.01));
    });
  });

  group('カスタム食品の編集・削除 純粋ロジック', () {
    const foodA = CustomFood(
      id: 'c_a',
      name: 'プロテインA',
      caloriesPer100g: 400,
      proteinPer100g: 75,
      fatPer100g: 5,
      carbsPer100g: 10,
      barcode: '4900000000001',
      servingGrams: 30,
      servingLabel: '1杯',
    );
    const foodB = CustomFood(
      id: 'c_b',
      name: 'プロテインバーB',
      caloriesPer100g: 450,
      proteinPer100g: 35,
      fatPer100g: 18,
      carbsPer100g: 32,
      barcode: '4900000000002',
      servingGrams: 40,
      servingLabel: '1本',
    );
    const foodC = CustomFood(
      id: 'c_c',
      name: 'ギリシャヨーグルトC',
      caloriesPer100g: 64,
      proteinPer100g: 10.6,
      fatPer100g: 0,
      carbsPer100g: 4.6,
    );

    test('upsertCustomFoodInList は既存 ID の編集時に位置を保って内容を更新する', () {
      final original = [foodA, foodB, foodC];
      const editedB = CustomFood(
        id: 'c_b',
        name: 'プロテインバーB（改訂）',
        caloriesPer100g: 430,
        proteinPer100g: 38,
        fatPer100g: 15,
        carbsPer100g: 30,
        barcode: '4900000-000002',
        servingGrams: 45,
        servingLabel: '1本',
      );

      final updated = upsertCustomFoodInList(original, editedB);

      // 元のリストを変更しない
      expect(original[1].name, 'プロテインバーB');
      expect(updated.map((f) => f.id).toList(), ['c_a', 'c_b', 'c_c']);
      expect(updated[1].name, 'プロテインバーB（改訂）');
      expect(updated[1].caloriesPer100g, 430);
      expect(updated[1].servingGrams, 45);
      expect(updated[1].barcode, '4900000000002');
    });

    test('upsertCustomFoodInList で編集時にバーコードを空にすると紐付けが外れる', () {
      final original = [foodA, foodB];
      const unlinkedA = CustomFood(
        id: 'c_a',
        name: 'プロテインA',
        caloriesPer100g: 400,
        proteinPer100g: 75,
        fatPer100g: 5,
        carbsPer100g: 10,
        barcode: '   ',
      );

      final updated = upsertCustomFoodInList(original, unlinkedA);
      expect(updated.first.barcode, isNull);
      expect(findCustomFoodByBarcode(updated, '4900000000001'), isNull);
    });

    test('upsertCustomFoodInList で編集時に別食品と同じバーコードを設定した場合は重複を除く', () {
      final original = [foodA, foodB];
      const reassignedB = CustomFood(
        id: 'c_b',
        name: 'プロテインバーB',
        caloriesPer100g: 450,
        proteinPer100g: 35,
        fatPer100g: 18,
        carbsPer100g: 32,
        barcode: '4900000000001',
      );

      final updated = upsertCustomFoodInList(original, reassignedB);
      expect(updated.length, 1);
      expect(updated.single.id, 'c_b');
      expect(
        findCustomFoodByBarcode(updated, '4900000000001')?.id,
        'c_b',
      );
    });

    test('removeCustomFoodById は指定 ID だけ除外し元のリストを変更しない', () {
      final original = [foodA, foodB, foodC];
      final updated = removeCustomFoodById(original, 'c_b');

      expect(original.length, 3);
      expect(updated.map((f) => f.id).toList(), ['c_a', 'c_c']);
      expect(findCustomFoodByBarcode(updated, '4900000000002'), isNull);
      expect(findCustomFoodByBarcode(updated, '4900000000001')?.id, 'c_a');
    });

    test('removeCustomFoodById は存在しない ID を指定しても安全に元の内容を保つ', () {
      final original = [foodA, foodB];
      final updated = removeCustomFoodById(original, 'not_found');

      expect(updated.map((f) => f.id).toList(), ['c_a', 'c_b']);
    });
  });
}

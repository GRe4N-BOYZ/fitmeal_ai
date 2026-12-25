import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/models/custom_food.dart';
import 'package:fitmeal_ai/models/dish_estimation.dart';
import 'package:fitmeal_ai/services/dish_estimation_service.dart';
import 'package:fitmeal_ai/services/food_database.dart';

void main() {
  final foodDb = FoodDatabase.parse(
    File('assets/foods.json').readAsStringSync(),
  );
  final templateDb = DishTemplateDatabase.parse(
    File('assets/dish_templates.json').readAsStringSync(),
  );
  final service = DishEstimationService(
    foodDb: foodDb,
    templateDb: templateDb,
  );

  group('DishTemplateDatabase と食品成分表の整合性', () {
    test('代表料理50品と型フォールバックの全材料が食品成分表の実在IDに紐付き、妥当な栄養素を計算できる', () {
      expect(templateDb.templates.length, 50);
      expect(templateDb.fallbacks.length, greaterThanOrEqualTo(10));

      for (final template in templateDb.templates) {
        expect(template.id, isNotEmpty);
        expect(template.name, isNotEmpty);
        expect(template.keywords, isNotEmpty);
        expect(template.ingredients, isNotEmpty);

        for (final ing in template.ingredients) {
          final food = foodDb.byId(ing.foodId);
          expect(
            food,
            isNotNull,
            reason:
                'テンプレート「${template.name}」の材料「${ing.name}」(${ing.foodId})が成分表に存在しません',
          );
          expect(ing.grams, greaterThan(0));
        }

        final calc = calculateIngredientsNutrition(
          template.ingredients,
          foodDb,
        );
        expect(calc.totalGrams, greaterThan(0));
        expect(calc.totalCalories, greaterThan(100));
        expect(calc.totalProtein, greaterThan(0));
      }

      for (final fallback in templateDb.fallbacks) {
        expect(fallback.id, isNotEmpty);
        expect(fallback.typeLabel, isNotEmpty);
        expect(fallback.ingredients, isNotEmpty);
        for (final ing in fallback.ingredients) {
          expect(
            foodDb.byId(ing.foodId),
            isNotNull,
            reason:
                '型フォールバック「${fallback.typeLabel}」の材料「${ing.name}」(${ing.foodId})が成分表に存在しません',
          );
        }
      }
    });
  });

  group('DishEstimationService ローカル推定', () {
    test('寿司・カルボナーラ等の代表料理がキーワードマッチでテンプレート推定され、内訳の合算と一致する', () {
      final sushi = service.estimateLocally('寿司');
      expect(sushi.source, DishEstimationSource.localTemplate);
      expect(sushi.dishName, '寿司');
      expect(sushi.matchedTemplateName, 'にぎり寿司（8貫）');
      expect(sushi.category, CustomFoodCategory.eatingOut);
      expect(sushi.ingredients, isNotEmpty);
      expect(sushi.servingGrams, greaterThan(200));
      expect(sushi.calories, greaterThan(300));

      // 内訳の合計と推定結果の合計が一致する
      final sumCalories = sushi.ingredients.fold<double>(
        0,
        (sum, ing) => sum + (ing.calories ?? 0),
      );
      expect(sushi.calories, closeTo(sumCalories, 1.0));

      final carbonara = service.estimateLocally('カルボナーラ');
      expect(carbonara.source, DishEstimationSource.localTemplate);
      expect(carbonara.matchedTemplateName, 'カルボナーラ');
      expect(
        carbonara.ingredients.any((ing) => ing.name.contains('スパゲッティ')),
        isTrue,
      );
      expect(
        carbonara.ingredients.any((ing) => ing.name.contains('ベーコン')),
        isTrue,
      );

      // ひらがな・表記ゆれでも一致する
      final carbonaraHira = service.estimateLocally('かるぼなーら');
      expect(carbonaraHira.source, DishEstimationSource.localTemplate);
      expect(carbonaraHira.matchedTemplateName, 'カルボナーラ');

      // より具体的なキーワード（「天ぷらそば」）が汎用キーワード（「そば」）に優先される
      final tempuraSoba = service.estimateLocally('天ぷらそば');
      expect(tempuraSoba.matchedTemplateName, '天ぷらそば');
    });

    test('テンプレート未一致の料理は「丼・麺・鍋・揚げ物・寿司」などの型フォールバックで概算される', () {
      final don = service.estimateLocally('特製ねぎトロ温玉丼');
      expect(don.source, DishEstimationSource.localFallback);
      expect(don.matchedTemplateName, '丼もの');
      expect(don.calories, greaterThan(400));
      expect(don.ingredients, isNotEmpty);

      final noodle = service.estimateLocally('鶏白湯塩麺');
      expect(noodle.source, DishEstimationSource.localFallback);
      expect(noodle.matchedTemplateName, '麺類');

      final nabe = service.estimateLocally('特製豆乳ごま鍋');
      expect(nabe.source, DishEstimationSource.localFallback);
      expect(nabe.matchedTemplateName, '鍋料理');

      final fried = service.estimateLocally('ささみ大葉チーズフライ');
      expect(fried.source, DishEstimationSource.localFallback);
      expect(fried.matchedTemplateName, '揚げ物');

      final sushiRoll = service.estimateLocally('カリフォルニア巻き');
      expect(sushiRoll.source, DishEstimationSource.localFallback);
      expect(sushiRoll.matchedTemplateName, '寿司・海鮮');

      // どの型にも当てはまらない未知料理は一般的な1人前料理へフォールバックする
      final unknown = service.estimateLocally('宇宙スペシャルプレート');
      expect(unknown.source, DishEstimationSource.localFallback);
      expect(unknown.matchedTemplateName, '一般的な1人前料理');
      expect(unknown.calories, greaterThan(200));
    });

    test('内訳材料のグラム量を変更すると成分表から合計カロリー・PFC・総重量が再計算される', () {
      final base = service.estimateLocally('カルボナーラ');
      final originalCalories = base.calories;
      final originalGrams = base.servingGrams;

      // 先頭の材料（スパゲッティ 240g）を半量（120g）に変更
      final updatedIngredients = [
        base.ingredients.first.copyWith(grams: 120),
        ...base.ingredients.skip(1),
      ];
      final recalculated = recalculateEstimationWithIngredients(
        base,
        updatedIngredients,
        foodDb,
      );

      expect(recalculated.servingGrams, closeTo(originalGrams - 120, 0.2));
      expect(recalculated.calories, lessThan(originalCalories));
      expect(recalculated.carbs, lessThan(base.carbs));
    });

    test('DishEstimationResult.toCustomFood で推定フラグ・カテゴリ・100g換算のカスタム食品を生成できる', () {
      final result = service.estimateLocally('カルボナーラ');
      final customFood = result.toCustomFood(
        id: 'custom_est_carbonara',
        categoryOverride: CustomFoodCategory.homeDish,
      );

      expect(customFood.id, 'custom_est_carbonara');
      expect(customFood.name, 'カルボナーラ');
      expect(customFood.category, CustomFoodCategory.homeDish);
      expect(customFood.isEstimated, isTrue);
      expect(customFood.estimateNote, contains('カルボナーラ'));
      expect(customFood.servingGrams, result.servingGrams);
      expect(customFood.servingLabel, '1人前');

      // 1人前重量でスケールすると元の推定カロリーに戻る
      final scaled = customFood.toFood().scale(customFood.servingGrams!);
      expect(scaled.kcal, closeTo(result.calories, 0.5));
      expect(scaled.protein, closeTo(result.protein, 0.2));
      expect(scaled.fat, closeTo(result.fat, 0.2));
      expect(scaled.carbs, closeTo(result.carbs, 0.2));
    });
  });
}

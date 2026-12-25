import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../models/custom_food.dart';
import '../models/dish_estimation.dart';
import 'food_database.dart';

/// レシピテンプレート集のデータベース（assets/dish_templates.json）。
class DishTemplateDatabase {
  final List<DishTemplate> templates;
  final List<DishFallbackPattern> fallbacks;

  const DishTemplateDatabase({
    required this.templates,
    required this.fallbacks,
  });

  static Future<DishTemplateDatabase> load() async {
    final raw = await rootBundle.loadString('assets/dish_templates.json');
    return DishTemplateDatabase.parse(raw);
  }

  /// テストからも使えるよう JSON 文字列のパースを分離。
  factory DishTemplateDatabase.parse(String raw) {
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final templates = (decoded['templates'] as List? ?? const [])
        .map((e) => DishTemplate.fromJson(e as Map<String, dynamic>))
        .toList();
    final fallbacks = (decoded['fallbacks'] as List? ?? const [])
        .map((e) => DishFallbackPattern.fromJson(e as Map<String, dynamic>))
        .toList();
    return DishTemplateDatabase(
      templates: templates,
      fallbacks: fallbacks,
    );
  }
}

/// 料理名を検索・比較しやすい形へ正規化する純粋関数。
///
/// 空白・中黒を除去し、小文字化・全角英数の半角化を行う。
String normalizeDishQuery(String raw) {
  final buffer = StringBuffer();
  for (final codeUnit in raw.trim().codeUnits) {
    // 全角英数字（！〜～）を半角へ寄せる
    if (codeUnit >= 0xFF01 && codeUnit <= 0xFF5E) {
      buffer.writeCharCode(codeUnit - 0xFEE0);
    } else {
      buffer.writeCharCode(codeUnit);
    }
  }
  return buffer
      .toString()
      .toLowerCase()
      .replaceAll(RegExp(r'[\s　・／/（）()【】「」]'), '');
}

double _round1(double value) => (value * 10).round() / 10.0;

/// 材料リストを成分表データベースで合算し、計算済み内訳と1人前合計を返す純粋関数。
({
  List<EstimatedIngredient> ingredients,
  double totalGrams,
  double totalCalories,
  double totalProtein,
  double totalFat,
  double totalCarbs,
}) calculateIngredientsNutrition(
  List<DishIngredientSpec> specs,
  FoodDatabase foodDb,
) {
  final calculated = <EstimatedIngredient>[];
  var totalGrams = 0.0;
  var totalCalories = 0.0;
  var totalProtein = 0.0;
  var totalFat = 0.0;
  var totalCarbs = 0.0;

  for (final spec in specs) {
    final safeGrams = spec.grams < 0 ? 0.0 : spec.grams;
    final food = foodDb.byId(spec.foodId);
    final scaled = food?.scale(safeGrams);
    final kcal = scaled?.kcal ?? 0.0;
    final protein = scaled?.protein ?? 0.0;
    final fat = scaled?.fat ?? 0.0;
    final carbs = scaled?.carbs ?? 0.0;

    totalGrams += safeGrams;
    totalCalories += kcal;
    totalProtein += protein;
    totalFat += fat;
    totalCarbs += carbs;

    calculated.add(
      EstimatedIngredient(
        name: spec.name,
        foodId: spec.foodId,
        foodName: food?.name,
        grams: _round1(safeGrams),
        calories: _round1(kcal),
        protein: _round1(protein),
        fat: _round1(fat),
        carbs: _round1(carbs),
      ),
    );
  }

  return (
    ingredients: calculated,
    totalGrams: _round1(totalGrams),
    totalCalories: _round1(totalCalories),
    totalProtein: _round1(totalProtein),
    totalFat: _round1(totalFat),
    totalCarbs: _round1(totalCarbs),
  );
}

/// 内訳材料のグラム数が編集されたときに、成分表から合計栄養素を再計算する純粋関数。
DishEstimationResult recalculateEstimationWithIngredients(
  DishEstimationResult current,
  List<EstimatedIngredient> updatedIngredients,
  FoodDatabase foodDb,
) {
  final specs = <DishIngredientSpec>[];
  for (final ing in updatedIngredients) {
    if (ing.foodId != null && ing.foodId!.isNotEmpty) {
      specs.add(
        DishIngredientSpec(
          name: ing.name,
          foodId: ing.foodId!,
          grams: ing.grams,
        ),
      );
    }
  }

  if (specs.isEmpty) {
    return current.copyWith(ingredients: updatedIngredients);
  }

  final calc = calculateIngredientsNutrition(specs, foodDb);
  return current.copyWith(
    servingGrams: calc.totalGrams > 0 ? calc.totalGrams : current.servingGrams,
    calories: calc.totalCalories,
    protein: calc.totalProtein,
    fat: calc.totalFat,
    carbs: calc.totalCarbs,
    ingredients: calc.ingredients,
  );
}

/// 料理名からローカル推定（レシピテンプレート分解＋型フォールバック）を行うエンジン。
class DishEstimationService {
  final FoodDatabase foodDb;
  final DishTemplateDatabase templateDb;

  const DishEstimationService({
    required this.foodDb,
    required this.templateDb,
  });

  /// 料理名から最も適合するテンプレートまたは型フォールバックで1人前の栄養素を推定する。
  ///
  /// 1. レシピテンプレート集のキーワードマッチを優先する（完全一致 → 最長一致）。
  /// 2. 一致しない場合は「丼・麺・鍋・揚げ物・寿司」などの型フォールバックへ当てはめる。
  /// 3. いずれの型にも当てはまらない場合は「一般的な1人前料理」の型で概算する。
  DishEstimationResult estimateLocally(String rawDishName) {
    final trimmed = rawDishName.trim();
    final displayName = trimmed.isEmpty ? '料理' : trimmed;
    final normalizedQuery = normalizeDishQuery(displayName);

    final matchedTemplate = _matchTemplate(normalizedQuery);
    if (matchedTemplate != null) {
      final calc = calculateIngredientsNutrition(
        matchedTemplate.ingredients,
        foodDb,
      );
      return DishEstimationResult(
        dishName: displayName,
        servingGrams: calc.totalGrams,
        servingLabel: matchedTemplate.servingLabel,
        calories: calc.totalCalories,
        protein: calc.totalProtein,
        fat: calc.totalFat,
        carbs: calc.totalCarbs,
        category: matchedTemplate.category,
        source: DishEstimationSource.localTemplate,
        matchedTemplateName: matchedTemplate.name,
        rationale:
            'レシピテンプレート「${matchedTemplate.name}」の材料構成を食品成分表から合算して推定しました。',
        ingredients: calc.ingredients,
      );
    }

    final matchedFallback = _matchFallback(normalizedQuery);
    final calc = calculateIngredientsNutrition(
      matchedFallback.ingredients,
      foodDb,
    );
    final rationale = matchedFallback.isGeneralDefault
        ? '該当するレシピが見つからなかったため、一般的な1人前料理の標準構成を食品成分表から概算しました。量や数値を調整して保存できます。'
        : '料理名から「${matchedFallback.typeLabel}」の型に当てはめ、代表的な材料構成を食品成分表から概算しました。';

    return DishEstimationResult(
      dishName: displayName,
      servingGrams: calc.totalGrams,
      servingLabel: matchedFallback.servingLabel,
      calories: calc.totalCalories,
      protein: calc.totalProtein,
      fat: calc.totalFat,
      carbs: calc.totalCarbs,
      category: matchedFallback.category,
      source: DishEstimationSource.localFallback,
      matchedTemplateName: matchedFallback.typeLabel,
      rationale: rationale,
      ingredients: calc.ingredients,
    );
  }

  DishTemplate? _matchTemplate(String normalizedQuery) {
    if (normalizedQuery.isEmpty) {
      return null;
    }

    DishTemplate? best;
    var bestScore = -1;

    for (final template in templateDb.templates) {
      final candidates = <String>[template.name, ...template.keywords];
      for (final candidate in candidates) {
        final normalizedCandidate = normalizeDishQuery(candidate);
        if (normalizedCandidate.isEmpty) {
          continue;
        }

        int score = -1;
        if (normalizedQuery == normalizedCandidate) {
          // 完全一致を最優先
          score = 10000 + normalizedCandidate.length;
        } else if (normalizedQuery.contains(normalizedCandidate)) {
          // 入力がキーワードを含む（例: 「濃厚カルボナーラ」→「カルボナーラ」）。
          // 短い汎用語より長い具体語（例: 「天ぷらそば」 > 「そば」）を優先する。
          score = 1000 + normalizedCandidate.length * 10;
        } else if (normalizedQuery.length >= 2 &&
            normalizedCandidate.contains(normalizedQuery)) {
          // テンプレート名が入力を含む（例: 「カルボ」→「カルボナーラ」）。
          score = 500 + normalizedQuery.length * 10;
        }

        if (score > bestScore) {
          bestScore = score;
          best = template;
        }
      }
    }

    return best;
  }

  DishFallbackPattern _matchFallback(String normalizedQuery) {
    DishFallbackPattern? best;
    var bestScore = -1;
    DishFallbackPattern? generalDefault;

    for (final pattern in templateDb.fallbacks) {
      if (pattern.isGeneralDefault) {
        generalDefault = pattern;
        continue;
      }
      for (final keyword in pattern.keywords) {
        final normalizedKeyword = normalizeDishQuery(keyword);
        if (normalizedKeyword.isEmpty) {
          continue;
        }
        if (normalizedQuery.contains(normalizedKeyword)) {
          final score = normalizedKeyword.length;
          if (score > bestScore) {
            bestScore = score;
            best = pattern;
          }
        }
      }
    }

    if (best != null) {
      return best;
    }
    if (generalDefault != null) {
      return generalDefault;
    }
    if (templateDb.fallbacks.isNotEmpty) {
      return templateDb.fallbacks.last;
    }
    return const DishFallbackPattern(
      id: 'fb_empty',
      typeLabel: '一般的な1人前料理',
      category: CustomFoodCategory.homeDish,
      servingLabel: '1人前',
      keywords: [],
      ingredients: [],
    );
  }
}

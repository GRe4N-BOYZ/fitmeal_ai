import 'custom_food.dart';

/// 料理推定の算出元。
enum DishEstimationSource {
  localTemplate('レシピテンプレート（ローカル）'),
  localFallback('料理の型から概算（ローカル）'),
  geminiApi('Gemini AI 推定');

  final String label;

  const DishEstimationSource(this.label);

  /// テンプレートに直接マッチしなかった（型フォールバックの）場合 true。
  bool get isLocalFallback => this == DishEstimationSource.localFallback;
}

/// レシピテンプレート・型フォールバックで定義する1材料の仕様。
///
/// 栄養素の値をベタ書きせず、[foodId] で日本食品標準成分表の食品に紐付ける。
class DishIngredientSpec {
  final String name;
  final String foodId;
  final double grams;

  const DishIngredientSpec({
    required this.name,
    required this.foodId,
    required this.grams,
  });

  factory DishIngredientSpec.fromJson(Map<String, dynamic> json) {
    return DishIngredientSpec(
      name: (json['name'] as String).trim(),
      foodId: (json['foodId'] as String).trim(),
      grams: (json['grams'] as num).toDouble(),
    );
  }
}

/// 代表料理のレシピテンプレート（assets/dish_templates.json の1件）。
class DishTemplate {
  final String id;
  final String name;
  final CustomFoodCategory category;
  final String servingLabel;
  final List<String> keywords;
  final List<DishIngredientSpec> ingredients;

  const DishTemplate({
    required this.id,
    required this.name,
    required this.category,
    required this.servingLabel,
    required this.keywords,
    required this.ingredients,
  });

  factory DishTemplate.fromJson(Map<String, dynamic> json) {
    return DishTemplate(
      id: (json['id'] as String).trim(),
      name: (json['name'] as String).trim(),
      category: CustomFoodCategory.fromName(json['category'] as String?),
      servingLabel: ((json['servingLabel'] as String?) ?? '1人前').trim(),
      keywords: (json['keywords'] as List? ?? const [])
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList(),
      ingredients: (json['ingredients'] as List? ?? const [])
          .map((e) => DishIngredientSpec.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// テンプレートに一致しない料理を「丼・麺・鍋・揚げ物・寿司」などの型に当てはめる定義。
class DishFallbackPattern {
  final String id;
  final String typeLabel;
  final CustomFoodCategory category;
  final String servingLabel;
  final List<String> keywords;
  final List<DishIngredientSpec> ingredients;

  const DishFallbackPattern({
    required this.id,
    required this.typeLabel,
    required this.category,
    required this.servingLabel,
    required this.keywords,
    required this.ingredients,
  });

  /// どのキーワードにも一致しなかったときに使う最終デフォルト型かどうか。
  bool get isGeneralDefault => keywords.isEmpty;

  factory DishFallbackPattern.fromJson(Map<String, dynamic> json) {
    return DishFallbackPattern(
      id: (json['id'] as String).trim(),
      typeLabel: (json['typeLabel'] as String).trim(),
      category: CustomFoodCategory.fromName(json['category'] as String?),
      servingLabel: ((json['servingLabel'] as String?) ?? '1人前').trim(),
      keywords: (json['keywords'] as List? ?? const [])
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList(),
      ingredients: (json['ingredients'] as List? ?? const [])
          .map((e) => DishIngredientSpec.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// 計算済みの材料内訳1件。
///
/// ローカル推定では成分表の [foodId]・100gあたり換算済みの栄養素を保持し、
/// 画面上で材料の量（g）を調整した際の再計算に使う。
/// Gemini AI 推定の補足内訳では [foodId] や栄養素が null の場合もある。
class EstimatedIngredient {
  final String name;
  final String? foodId;
  final String? foodName;
  final double grams;
  final double? calories;
  final double? protein;
  final double? fat;
  final double? carbs;

  const EstimatedIngredient({
    required this.name,
    required this.grams,
    this.foodId,
    this.foodName,
    this.calories,
    this.protein,
    this.fat,
    this.carbs,
  });

  EstimatedIngredient copyWith({
    String? name,
    String? foodId,
    String? foodName,
    double? grams,
    double? calories,
    double? protein,
    double? fat,
    double? carbs,
  }) {
    return EstimatedIngredient(
      name: name ?? this.name,
      foodId: foodId ?? this.foodId,
      foodName: foodName ?? this.foodName,
      grams: grams ?? this.grams,
      calories: calories ?? this.calories,
      protein: protein ?? this.protein,
      fat: fat ?? this.fat,
      carbs: carbs ?? this.carbs,
    );
  }
}

/// 料理名推定の結果（1人前あたりのカロリー・PFC・重量・根拠・内訳）。
class DishEstimationResult {
  final String dishName;
  final double servingGrams;
  final String servingLabel;
  final double calories;
  final double protein;
  final double fat;
  final double carbs;
  final CustomFoodCategory category;
  final DishEstimationSource source;
  final String? matchedTemplateName;
  final String rationale;
  final List<EstimatedIngredient> ingredients;

  const DishEstimationResult({
    required this.dishName,
    required this.servingGrams,
    required this.servingLabel,
    required this.calories,
    required this.protein,
    required this.fat,
    required this.carbs,
    required this.category,
    required this.source,
    required this.rationale,
    this.matchedTemplateName,
    this.ingredients = const [],
  });

  /// 編集後の値を含めてカスタム食品（推定フラグ付き）へ変換する。
  /// 1人前の値から 100g あたりへ換算して保存するルール（AGENTS.md）に従う。
  CustomFood toCustomFood({
    required String id,
    String? nameOverride,
    double? servingGramsOverride,
    String? servingLabelOverride,
    double? caloriesOverride,
    double? proteinOverride,
    double? fatOverride,
    double? carbsOverride,
    CustomFoodCategory? categoryOverride,
  }) {
    final finalName = (nameOverride ?? dishName).trim();
    final finalServingGrams = servingGramsOverride ?? servingGrams;
    final finalServingLabel = (servingLabelOverride ?? servingLabel).trim();
    return CustomFood.fromServing(
      id: id,
      name: finalName,
      servingGrams: finalServingGrams,
      caloriesPerServing: caloriesOverride ?? calories,
      proteinPerServing: proteinOverride ?? protein,
      fatPerServing: fatOverride ?? fat,
      carbsPerServing: carbsOverride ?? carbs,
      servingLabel: finalServingLabel.isEmpty ? '1人前' : finalServingLabel,
      category: categoryOverride ?? category,
      isEstimated: true,
      estimateNote: rationale,
    );
  }

  DishEstimationResult copyWith({
    String? dishName,
    double? servingGrams,
    String? servingLabel,
    double? calories,
    double? protein,
    double? fat,
    double? carbs,
    CustomFoodCategory? category,
    DishEstimationSource? source,
    String? matchedTemplateName,
    String? rationale,
    List<EstimatedIngredient>? ingredients,
  }) {
    return DishEstimationResult(
      dishName: dishName ?? this.dishName,
      servingGrams: servingGrams ?? this.servingGrams,
      servingLabel: servingLabel ?? this.servingLabel,
      calories: calories ?? this.calories,
      protein: protein ?? this.protein,
      fat: fat ?? this.fat,
      carbs: carbs ?? this.carbs,
      category: category ?? this.category,
      source: source ?? this.source,
      matchedTemplateName: matchedTemplateName ?? this.matchedTemplateName,
      rationale: rationale ?? this.rationale,
      ingredients: ingredients ?? this.ingredients,
    );
  }
}

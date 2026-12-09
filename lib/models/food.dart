/// 食品（日本食品標準成分表の1行）。栄養素はいずれも可食部100gあたり。
class Food {
  final String id;
  final String group;
  final String name;
  final double? kcal;
  final double? protein;
  final double? fat;
  final double? carbs;
  final double? fiber;
  final double? salt;
  final double? potassium;
  final double? calcium;
  final double? iron;
  final double? vitaminC;

  const Food({
    required this.id,
    required this.group,
    required this.name,
    this.kcal,
    this.protein,
    this.fat,
    this.carbs,
    this.fiber,
    this.salt,
    this.potassium,
    this.calcium,
    this.iron,
    this.vitaminC,
  });

  factory Food.fromJson(Map<String, dynamic> j) => Food(
        id: j['food_id'] as String,
        group: (j['group'] ?? '') as String,
        name: j['name'] as String,
        kcal: (j['energy_kcal'] as num?)?.toDouble(),
        protein: (j['protein_g'] as num?)?.toDouble(),
        fat: (j['fat_g'] as num?)?.toDouble(),
        carbs: (j['carbs_g'] as num?)?.toDouble(),
        fiber: (j['fiber_g'] as num?)?.toDouble(),
        salt: (j['salt_g'] as num?)?.toDouble(),
        potassium: (j['potassium_mg'] as num?)?.toDouble(),
        calcium: (j['calcium_mg'] as num?)?.toDouble(),
        iron: (j['iron_mg'] as num?)?.toDouble(),
        vitaminC: (j['vitamin_c_mg'] as num?)?.toDouble(),
      );

  /// 指定グラムに換算した栄養素を返す
  FoodNutrition scale(double grams) => FoodNutrition(
        kcal: _s(kcal, grams),
        protein: _s(protein, grams),
        fat: _s(fat, grams),
        carbs: _s(carbs, grams),
        fiber: _s(fiber, grams),
        salt: _s(salt, grams),
      );

  static double? _s(double? per100, double grams) =>
      per100 == null ? null : per100 * grams / 100;
}

/// 換算後の栄養素
class FoodNutrition {
  final double? kcal;
  final double? protein;
  final double? fat;
  final double? carbs;
  final double? fiber;
  final double? salt;

  const FoodNutrition({
    this.kcal,
    this.protein,
    this.fat,
    this.carbs,
    this.fiber,
    this.salt,
  });
}

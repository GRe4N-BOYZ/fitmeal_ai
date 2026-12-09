class Meal {
  final String type;
  final String foodName;
  final double quantity;

  // 食品成分表の食品番号（手入力などDB未連携の場合は null）
  final String? foodId;

  //100gあたりの栄養素
  final double caloriesPer100g;
  final double proteinPer100g;
  final double fatPer100g;
  final double carbsPer100g;

  const Meal({
    required this.type,
    required this.foodName,
    required this.quantity,
    this.foodId,
    required this.caloriesPer100g,
    required this.proteinPer100g,
    required this.fatPer100g,
    required this.carbsPer100g,
  });

  // 実際に食べた量から計算
  double get calories {
    return caloriesPer100g * quantity / 100;
  }

  double get protein {
    return proteinPer100g * quantity / 100;
  }

  double get fat {
    return fatPer100g * quantity / 100;
  }

  double get carbs {
    return carbsPer100g * quantity / 100;
  }

  Map<String, dynamic> toMap() {
    return {
      'type': type,
      'foodName': foodName,
      'quantity': quantity,
      'foodId': foodId,
      'caloriesPer100g': caloriesPer100g,
      'proteinPer100g': proteinPer100g,
      'fatPer100g': fatPer100g,
      'carbsPer100g': carbsPer100g,
    };
  }

  factory Meal.fromMap(Map<String, dynamic> map) {
    return Meal(
      type: map['type'] as String,
      foodName: map['foodName'] as String,
      quantity: (map['quantity'] as num).toDouble(),
      foodId: map['foodId'] as String?,
      caloriesPer100g: (map['caloriesPer100g'] as num).toDouble(),
      proteinPer100g: (map['proteinPer100g'] as num).toDouble(),
      fatPer100g: (map['fatPer100g'] as num).toDouble(),
      carbsPer100g: (map['carbsPer100g'] as num).toDouble(),
    );
  }
}

class NutritionSummary {
  final double calories;
  final double protein;
  final double fat;
  final double carbs;

  const NutritionSummary({
    this.calories = 0,
    this.protein = 0,
    this.fat = 0,
    this.carbs = 0,
  });

  NutritionSummary add(Meal meal) {
    return NutritionSummary(
      calories: calories + meal.calories,
      protein: protein + meal.protein,
      fat: fat + meal.fat,
      carbs: carbs + meal.carbs,
    );
  }
}

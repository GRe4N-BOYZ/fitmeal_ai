class Meal {
  final String type;
  final String foodName;
  final double quantity;

  // 食品成分表の食品番号（手入力などDB未連携の場合は null）
  final String? foodId;

  // 記録日時（const 生成や旧データ互換のため内部では nullable で保持し、date で補完する）
  final DateTime? _date;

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
    // 呼び出し側からは date: で渡せる（Dart の private named parameter）
    this._date,
    required this.caloriesPer100g,
    required this.proteinPer100g,
    required this.fatPer100g,
    required this.carbsPer100g,
  });

  // 記録日時。未指定の場合は現在日時（今日）を返す
  DateTime get date => _date ?? DateTime.now();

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
      'date': date.toIso8601String(),
      'caloriesPer100g': caloriesPer100g,
      'proteinPer100g': proteinPer100g,
      'fatPer100g': fatPer100g,
      'carbsPer100g': carbsPer100g,
    };
  }

  factory Meal.fromMap(Map<String, dynamic> map) {
    // 旧データ（date キーがない場合）は今日の日付で補完して後方互換を保つ
    final rawDate = map['date'] as String?;
    final parsedDate = rawDate != null ? DateTime.tryParse(rawDate) : null;

    return Meal(
      type: map['type'] as String,
      foodName: map['foodName'] as String,
      quantity: (map['quantity'] as num).toDouble(),
      foodId: map['foodId'] as String?,
      date: parsedDate ?? DateTime.now(),
      caloriesPer100g: (map['caloriesPer100g'] as num).toDouble(),
      proteinPer100g: (map['proteinPer100g'] as num).toDouble(),
      fatPer100g: (map['fatPer100g'] as num).toDouble(),
      carbsPer100g: (map['carbsPer100g'] as num).toDouble(),
    );
  }
}

/// 2つの日時が同じ日付（年・月・日）かどうかを判定する。
bool isSameDate(DateTime a, DateTime b) {
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

/// 時刻を切り捨てて年月日だけの DateTime を返す。
DateTime dateOnly(DateTime date) {
  return DateTime(date.year, date.month, date.day);
}

/// 指定した日付に一致する食事記録だけを絞り込んで返す。
List<Meal> filterMealsByDate(List<Meal> meals, DateTime targetDate) {
  return meals.where((meal) => isSameDate(meal.date, targetDate)).toList();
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

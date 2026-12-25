/// 食事の区分（朝食・昼食・夕食・間食）。
enum MealType {
  breakfast('朝食', '🍳'),
  lunch('昼食', '🍱'),
  dinner('夕食', '🌙'),
  snack('間食', '🍪');

  /// 画面表示・旧データ互換用の日本語ラベル
  final String label;

  /// スロット見出しや区分チップに添えるアイコン絵文字
  final String emoji;

  const MealType(this.label, this.emoji);
}

/// 理想のPFCエネルギー比（厚生労働省「日本人の食事摂取基準」の目安範囲内）。
/// 育成コア（pet_growth.dart）と同じ基準で統一し、画面表示でも一貫させる。
const double idealProteinRatio = 0.20;
const double idealFatRatio = 0.25;
const double idealCarbsRatio = 0.55;

/// 記録時刻から食事区分を自動判定する純粋関数。
///
/// - 5:00〜9:59: 朝食
/// - 10:00〜14:59: 昼食
/// - 15:00〜21:59: 夕食
/// - それ以外（22:00〜4:59）: 間食
MealType inferMealType(DateTime dateTime) {
  final hour = dateTime.hour;
  if (hour >= 5 && hour < 10) {
    return MealType.breakfast;
  }
  if (hour >= 10 && hour < 15) {
    return MealType.lunch;
  }
  if (hour >= 15 && hour < 22) {
    return MealType.dinner;
  }
  return MealType.snack;
}

/// 文字列（enum名または日本語ラベル）から [MealType] を復元する純粋関数。
/// 解釈できない場合は null を返す。
MealType? parseMealType(String? value) {
  if (value == null || value.isEmpty) {
    return null;
  }
  for (final type in MealType.values) {
    if (type.name == value || type.label == value) {
      return type;
    }
  }
  return null;
}

class Meal {
  // 旧データ互換・const 生成のため内部では nullable で保持し、
  // mealType / type ゲッターで補完する
  final String? _type;
  final MealType? _mealType;

  final String foodName;
  final double quantity;

  // 食品成分表の食品番号（手入力などDB未連携の場合は null）
  final String? foodId;

  // 記録日時（const 生成や旧データ互換のため内部では nullable で保持し、date で補完する）
  final DateTime? _date;

  // 100gあたりの栄養素
  final double caloriesPer100g;
  final double proteinPer100g;
  final double fatPer100g;
  final double carbsPer100g;

  const Meal({
    // 呼び出し側からは type: / mealType: / date: で渡せる（Dart の private named parameter）
    this._type,
    this._mealType,
    required this.foodName,
    required this.quantity,
    this.foodId,
    this._date,
    required this.caloriesPer100g,
    required this.proteinPer100g,
    required this.fatPer100g,
    required this.carbsPer100g,
  });

  // 記録日時。未指定の場合は現在日時（今日）を返す
  DateTime get date => _date ?? DateTime.now();

  /// 食事区分。明示指定があればそれを返し、なければ旧文字列 [type] から変換、
  /// それも無ければ記録時刻から自動判定する。
  MealType get mealType =>
      _mealType ?? parseMealType(_type) ?? inferMealType(date);

  /// 既存コード互換の日本語区分ラベル（例: '朝食'）。
  String get type => _type ?? mealType.label;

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

  /// 一部の項目（量・食事区分・日付など）だけを差し替えた新しい Meal を返す。
  /// 100gあたりの栄養素や foodId は変更指定がなければそのまま維持する。
  Meal copyWith({
    MealType? mealType,
    String? foodName,
    double? quantity,
    String? foodId,
    DateTime? date,
    double? caloriesPer100g,
    double? proteinPer100g,
    double? fatPer100g,
    double? carbsPer100g,
  }) {
    final resolvedType = mealType ?? this.mealType;
    return Meal(
      type: resolvedType.label,
      mealType: resolvedType,
      foodName: foodName ?? this.foodName,
      quantity: quantity ?? this.quantity,
      foodId: foodId ?? this.foodId,
      date: date ?? this.date,
      caloriesPer100g: caloriesPer100g ?? this.caloriesPer100g,
      proteinPer100g: proteinPer100g ?? this.proteinPer100g,
      fatPer100g: fatPer100g ?? this.fatPer100g,
      carbsPer100g: carbsPer100g ?? this.carbsPer100g,
    );
  }

  Map<String, dynamic> toMap() {
    final resolvedType = mealType;
    return {
      'type': resolvedType.label,
      'mealType': resolvedType.name,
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
    final resolvedDate = parsedDate ?? DateTime.now();

    // mealType（enum名）を優先し、なければ旧 type（日本語ラベル）、
    // いずれも無い既存データは記録時刻から自動判定する
    final resolvedMealType =
        parseMealType(map['mealType'] as String?) ??
        parseMealType(map['type'] as String?) ??
        inferMealType(resolvedDate);

    return Meal(
      type: resolvedMealType.label,
      mealType: resolvedMealType,
      foodName: map['foodName'] as String,
      quantity: (map['quantity'] as num).toDouble(),
      foodId: map['foodId'] as String?,
      date: resolvedDate,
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

/// 元の記録時刻（時・分・秒）を保持したまま、年月日だけを [targetDate] へ変更する純粋関数。
DateTime updateMealDatePreservingTime(DateTime original, DateTime targetDate) {
  return DateTime(
    targetDate.year,
    targetDate.month,
    targetDate.day,
    original.hour,
    original.minute,
    original.second,
    original.millisecond,
    original.microsecond,
  );
}

/// 指定インデックスの食事記録を差し替えた新しいリストを返す純粋関数（元のリストは変更しない）。
/// 範囲外インデックスの場合は元と同じ内容のコピーを返す。
List<Meal> replaceMealAt(List<Meal> meals, int index, Meal updated) {
  final next = List<Meal>.from(meals);
  if (index < 0 || index >= next.length) {
    return next;
  }
  next[index] = updated;
  return next;
}

/// 指定インデックスの食事記録を取り除いた新しいリストを返す純粋関数（元のリストは変更しない）。
/// 範囲外インデックスの場合は元と同じ内容のコピーを返す。
List<Meal> removeMealAt(List<Meal> meals, int index) {
  final next = List<Meal>.from(meals);
  if (index < 0 || index >= next.length) {
    return next;
  }
  next.removeAt(index);
  return next;
}

/// 直近の記録から食品名で重複を除いた一覧を最大 [limit] 件返す純粋関数。
///
/// 記録日時が新しいものを優先し、同じ日時の場合はリスト後方（後から追加された記録）を優先する。
List<Meal> extractRecentUniqueMeals(List<Meal> meals, {int limit = 8}) {
  if (meals.isEmpty || limit <= 0) {
    return [];
  }

  final indexed = meals.asMap().entries.toList()
    ..sort((a, b) {
      final dateCompare = b.value.date.compareTo(a.value.date);
      if (dateCompare != 0) {
        return dateCompare;
      }
      return b.key.compareTo(a.key);
    });

  final seenNames = <String>{};
  final result = <Meal>[];

  for (final entry in indexed) {
    final key = entry.value.foodName.trim();
    if (key.isEmpty || seenNames.contains(key)) {
      continue;
    }
    seenNames.add(key);
    result.add(entry.value);
    if (result.length >= limit) {
      break;
    }
  }

  return result;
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

  /// タンパク質・脂質・炭水化物それぞれのエネルギー量（kcal）
  /// （P: 4kcal/g, F: 9kcal/g, C: 4kcal/g）
  double get proteinKcal => protein * 4.0;
  double get fatKcal => fat * 9.0;
  double get carbsKcal => carbs * 4.0;

  double get totalPfcKcal => proteinKcal + fatKcal + carbsKcal;

  /// PFCそれぞれのエネルギー構成比（0.0〜1.0）。記録がない場合は 0.0。
  double get proteinRatio =>
      totalPfcKcal > 0 ? proteinKcal / totalPfcKcal : 0.0;
  double get fatRatio => totalPfcKcal > 0 ? fatKcal / totalPfcKcal : 0.0;
  double get carbsRatio => totalPfcKcal > 0 ? carbsKcal / totalPfcKcal : 0.0;

  NutritionSummary add(Meal meal) {
    return NutritionSummary(
      calories: calories + meal.calories,
      protein: protein + meal.protein,
      fat: fat + meal.fat,
      carbs: carbs + meal.carbs,
    );
  }
}

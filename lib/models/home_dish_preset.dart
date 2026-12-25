import 'custom_food.dart';
import 'food.dart';
import 'unit_preset.dart';

/// 家庭料理プリセット（assets/home_dish_presets.json の1品目）。
///
/// 方針:
/// - 鍋物・カレー・味噌汁など家庭の混合料理を「測らなくても続く」形で登録できるよう、
///   1人前あたりの代表的な推定値を保持する。
/// - 全品が推定値であるため [estimated] を保持し、画面上で「推定」と明示する。
///
/// 栄養素の換算方針（AGENTS.md のデータ設計ルールに準拠）:
/// - [Meal] は「100gあたり栄養素 × quantity / 100」で表示時に換算する。
/// - 1人前の目安重量 [servingGrams] から 100g あたりの栄養素へ換算して保持し、
///   記録時は「1人前（[servingGrams]g）」＋量感（少なめ0.7 / ふつう1.0 / 多め1.3）で登録する。
class HomeDishPreset {
  /// Meal.foodId として紐付ける安定ID（JSONに id が無ければ `home_dish:<料理名>` を使用）。
  final String id;

  /// 料理名（例: 'キムチ鍋（1人前）', 'カレーライス', '味噌汁'）。
  final String name;

  /// 1人前あたりのエネルギー（kcal）。
  final double calories;

  /// 1人前あたりのタンパク質（g）。
  final double protein;

  /// 1人前あたりの脂質（g）。
  final double fat;

  /// 1人前あたりの炭水化物（g）。
  final double carbs;

  /// 1人前の目安重量（g）。
  final double servingGrams;

  /// 推定値かどうか（家庭料理プリセットは原則すべて true）。
  final bool estimated;

  /// 推定値の注記（例: '家庭料理の代表的な推定値'）。
  final String? estimateNote;

  /// 出典表記（例: '推定'）。
  final String source;

  const HomeDishPreset({
    required this.id,
    required this.name,
    required this.calories,
    required this.protein,
    required this.fat,
    required this.carbs,
    required this.servingGrams,
    this.estimated = true,
    this.estimateNote,
    this.source = '推定',
  });

  factory HomeDishPreset.fromJson(Map<String, dynamic> j) {
    final name = (j['name'] as String).trim();
    final rawId = j['id'] as String?;
    final id = (rawId != null && rawId.trim().isNotEmpty)
        ? rawId.trim()
        : 'home_dish:$name';

    return HomeDishPreset(
      id: id,
      name: name,
      calories: (j['calories'] as num).toDouble(),
      protein: (j['protein'] as num).toDouble(),
      fat: (j['fat'] as num).toDouble(),
      carbs: (j['carbs'] as num).toDouble(),
      servingGrams: (j['servingGrams'] as num).toDouble(),
      estimated: j['estimated'] != false,
      estimateNote: j['estimateNote'] as String?,
      source: (j['source'] ?? '推定') as String,
    );
  }

  /// Meal.caloriesPer100g に保存する値（1人前あたり栄養素を100g基準へ換算）。
  double get caloriesPer100g =>
      convertServingToPer100g(value: calories, servingGrams: servingGrams);

  /// Meal.proteinPer100g に保存する値。
  double get proteinPer100g =>
      convertServingToPer100g(value: protein, servingGrams: servingGrams);

  /// Meal.fatPer100g に保存する値。
  double get fatPer100g =>
      convertServingToPer100g(value: fat, servingGrams: servingGrams);

  /// Meal.carbsPer100g に保存する値。
  double get carbsPer100g =>
      convertServingToPer100g(value: carbs, servingGrams: servingGrams);

  /// 「1人前」の単位プリセット。
  UnitOption get unitOption => UnitOption(unit: '1人前', grams: servingGrams);

  /// 人前数（例: 0.7 / 1.0 / 1.3）から Meal.quantity（g）へ変換する。
  double quantityForServings(double servings) =>
      unitOption.applyFactor(servings);

  /// 食事追加画面で共通に扱える Food モデルへ変換する。
  Food toFood() {
    return Food(
      id: id,
      group: '家庭料理プリセット',
      name: name,
      kcal: caloriesPer100g,
      protein: proteinPer100g,
      fat: fatPer100g,
      carbs: carbsPer100g,
    );
  }
}

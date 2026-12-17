/// 食品の単位選択肢（例: 「1杯」= 150g）。
class UnitOption {
  final String unit;
  final double grams;

  const UnitOption({
    required this.unit,
    required this.grams,
  });

  factory UnitOption.fromJson(Map<String, dynamic> j) => UnitOption(
        unit: j['unit'] as String,
        grams: (j['grams'] as num).toDouble(),
      );

  /// 量感係数を掛けたグラム数を返す。
  /// 浮動小数点の丸め誤差（例: 55.99999999999999）を防ぐため小数第1位で丸める。
  double applyFactor(double factor) => (grams * factor * 10).round() / 10;
}

/// 特定食品に紐づく単位プリセット（assets/units.json の presets 1件分）。
/// 栄養素の計算は FoodDatabase（100gあたり）とグラム数から行うため、
/// ここでは食品ID・表示名・単位・目安グラム数だけを保持する。
class FoodUnitPreset {
  final String foodId;
  final String foodName;
  final String label;
  final UnitOption option;

  const FoodUnitPreset({
    required this.foodId,
    required this.foodName,
    required this.label,
    required this.option,
  });

  factory FoodUnitPreset.fromJson(Map<String, dynamic> j) => FoodUnitPreset(
        foodId: j['food_id'] as String,
        foodName: j['food_name'] as String,
        label: j['label'] as String,
        option: UnitOption.fromJson(j),
      );
}

/// 量感の選択肢（例: 「少なめ」×0.7 / 「ふつう」×1.0 / 「多め」×1.3）。
class AmountLevel {
  final String label;
  final double factor;

  const AmountLevel({
    required this.label,
    required this.factor,
  });
}

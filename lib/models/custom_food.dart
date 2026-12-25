import 'food.dart';
import 'unit_preset.dart';

/// カスタム食品登録フォームでの栄養素入力基準。
enum NutritionInputBasis {
  per100g('100gあたり'),
  perServing('1食分あたり');

  final String label;

  const NutritionInputBasis(this.label);
}

/// 1食分あたりの栄養素を 100g あたりへ換算する純粋関数。
///
/// 浮動小数点の丸め誤差を抑えつつ 1食分へ戻したときの精度を保つため、
/// 小数第2位で丸めて返す。
double convertServingToPer100g({
  required double value,
  required double servingGrams,
}) {
  if (servingGrams <= 0) {
    throw ArgumentError.value(
      servingGrams,
      'servingGrams',
      '1食分の量は 0 より大きい値を指定してください',
    );
  }
  return (value * 100 / servingGrams * 100).round() / 100.0;
}

/// バーコード文字列の空白・ハイフンを除いて正規化する。
String normalizeBarcode(String raw) {
  return raw.replaceAll(RegExp(r'[\s\-]'), '').trim();
}

/// ユーザーが登録するカスタム食品（および市販定番商品プリセット）。
///
/// Meal と同様に「100gあたりの栄養素」を保持し、食事記録時にグラム数で換算する。
/// 1食分の量（servingGrams）が設定されていれば、食事追加画面の単位プリセットとして使える。
class CustomFood {
  final String id;
  final String name;
  final double caloriesPer100g;
  final double proteinPer100g;
  final double fatPer100g;
  final double carbsPer100g;

  /// JANコード等のバーコード（任意）。
  final String? barcode;

  /// 1食分の目安量（g・任意）。設定時は単位プリセットとして利用される。
  final double? servingGrams;

  /// 1食分の単位表示名（例: '1杯', '1パック', '1個'）。未指定時は '1食分'。
  final String? servingLabel;

  /// アプリ同梱の定番商品プリセットかどうか（ユーザー登録分は false）。
  final bool isPreset;

  const CustomFood({
    required this.id,
    required this.name,
    required this.caloriesPer100g,
    required this.proteinPer100g,
    required this.fatPer100g,
    required this.carbsPer100g,
    this.barcode,
    this.servingGrams,
    this.servingLabel,
    this.isPreset = false,
  });

  /// 1食分あたりの栄養素と 1食分の量（g）から、100gあたりに換算した CustomFood を生成する。
  factory CustomFood.fromServing({
    required String id,
    required String name,
    required double servingGrams,
    required double caloriesPerServing,
    required double proteinPerServing,
    required double fatPerServing,
    required double carbsPerServing,
    String? barcode,
    String? servingLabel,
    bool isPreset = false,
  }) {
    final normalizedBarcode = barcode != null && barcode.trim().isNotEmpty
        ? normalizeBarcode(barcode)
        : null;
    return CustomFood(
      id: id,
      name: name,
      caloriesPer100g: convertServingToPer100g(
        value: caloriesPerServing,
        servingGrams: servingGrams,
      ),
      proteinPer100g: convertServingToPer100g(
        value: proteinPerServing,
        servingGrams: servingGrams,
      ),
      fatPer100g: convertServingToPer100g(
        value: fatPerServing,
        servingGrams: servingGrams,
      ),
      carbsPer100g: convertServingToPer100g(
        value: carbsPerServing,
        servingGrams: servingGrams,
      ),
      barcode: normalizedBarcode,
      servingGrams: servingGrams,
      servingLabel: servingLabel,
      isPreset: isPreset,
    );
  }

  /// 1食分の量が設定されている場合、食事追加画面の単位プリセットを返す。
  UnitOption? get unitOption {
    final grams = servingGrams;
    if (grams == null || grams <= 0) {
      return null;
    }
    final label =
        (servingLabel != null && servingLabel!.trim().isNotEmpty)
        ? servingLabel!.trim()
        : '1食分';
    return UnitOption(unit: label, grams: grams);
  }

  /// 食事追加画面で共通に扱える Food モデルへ変換する。
  Food toFood() {
    return Food(
      id: id,
      group: isPreset ? '定番商品' : 'カスタム食品',
      name: name,
      kcal: caloriesPer100g,
      protein: proteinPer100g,
      fat: fatPer100g,
      carbs: carbsPer100g,
    );
  }

  CustomFood copyWith({
    String? id,
    String? name,
    double? caloriesPer100g,
    double? proteinPer100g,
    double? fatPer100g,
    double? carbsPer100g,
    String? barcode,
    double? servingGrams,
    String? servingLabel,
    bool? isPreset,
  }) {
    return CustomFood(
      id: id ?? this.id,
      name: name ?? this.name,
      caloriesPer100g: caloriesPer100g ?? this.caloriesPer100g,
      proteinPer100g: proteinPer100g ?? this.proteinPer100g,
      fatPer100g: fatPer100g ?? this.fatPer100g,
      carbsPer100g: carbsPer100g ?? this.carbsPer100g,
      barcode: barcode ?? this.barcode,
      servingGrams: servingGrams ?? this.servingGrams,
      servingLabel: servingLabel ?? this.servingLabel,
      isPreset: isPreset ?? this.isPreset,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'caloriesPer100g': caloriesPer100g,
      'proteinPer100g': proteinPer100g,
      'fatPer100g': fatPer100g,
      'carbsPer100g': carbsPer100g,
      'barcode': barcode,
      'servingGrams': servingGrams,
      'servingLabel': servingLabel,
    };
  }

  factory CustomFood.fromMap(Map<String, dynamic> map) {
    final rawBarcode = map['barcode'] as String?;
    final cleanedBarcode = rawBarcode != null && rawBarcode.trim().isNotEmpty
        ? normalizeBarcode(rawBarcode)
        : null;

    return CustomFood(
      id: map['id'] as String,
      name: map['name'] as String,
      caloriesPer100g: (map['caloriesPer100g'] as num).toDouble(),
      proteinPer100g: (map['proteinPer100g'] as num).toDouble(),
      fatPer100g: (map['fatPer100g'] as num).toDouble(),
      carbsPer100g: (map['carbsPer100g'] as num).toDouble(),
      barcode: cleanedBarcode,
      servingGrams: (map['servingGrams'] as num?)?.toDouble(),
      servingLabel: map['servingLabel'] as String?,
      isPreset: false,
    );
  }
}

/// 食事追加画面の「よく使う食品」に表示する市販定番商品のプリセット。
///
/// 注意: 以下の数値は市販商品の一般的な代表値（100gあたり）であり、
/// 文部科学省「日本食品標準成分表（八訂）増補2023年」からの引用ではない。
/// 商品によって栄養成分は異なるため、正確な値で記録したい場合はカスタム食品として登録する。
const List<CustomFood> defaultProductPresets = [
  CustomFood(
    id: 'preset_whey_protein',
    name: 'ホエイプロテイン',
    // 一般的なホエイプロテインの代表値（1食30gあたり 約120kcal / P22.5g / F1.8g / C3.6g）
    caloriesPer100g: 400.0,
    proteinPer100g: 75.0,
    fatPer100g: 6.0,
    carbsPer100g: 12.0,
    servingGrams: 30.0,
    servingLabel: '1杯',
    isPreset: true,
  ),
  CustomFood(
    id: 'preset_salad_chicken',
    name: 'サラダチキン',
    // 一般的なプレーンサラダチキンの代表値（1パック110gあたり 約116kcal / P25.3g / F1.3g / C0.6g）
    caloriesPer100g: 105.0,
    proteinPer100g: 23.0,
    fatPer100g: 1.2,
    carbsPer100g: 0.5,
    servingGrams: 110.0,
    servingLabel: '1パック',
    isPreset: true,
  ),
  CustomFood(
    id: 'preset_greek_yogurt',
    name: 'ギリシャヨーグルト（無糖）',
    // 一般的な無脂肪・無糖ギリシャヨーグルトの代表値（1個110gあたり 約70kcal / P11.0g / F0.2g / C5.5g）
    caloriesPer100g: 64.0,
    proteinPer100g: 10.0,
    fatPer100g: 0.2,
    carbsPer100g: 5.0,
    servingGrams: 110.0,
    servingLabel: '1個',
    isPreset: true,
  ),
  CustomFood(
    id: 'preset_protein_bar',
    name: 'プロテインバー',
    // 一般的なプロテインバーの代表値（1本40gあたり 約180kcal / P15.0g / F8.0g / C12.0g）
    caloriesPer100g: 450.0,
    proteinPer100g: 37.5,
    fatPer100g: 20.0,
    carbsPer100g: 30.0,
    servingGrams: 40.0,
    servingLabel: '1本',
    isPreset: true,
  ),
];

/// カスタム食品リストを食品名・バーコードで検索する純粋関数。
List<CustomFood> searchCustomFoods(List<CustomFood> foods, String query) {
  final trimmed = query.trim();
  if (trimmed.isEmpty) {
    return const [];
  }

  final normalizedQuery = trimmed.toLowerCase();
  final normalizedCode = normalizeBarcode(trimmed);
  final terms = normalizedQuery
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();

  return foods.where((food) {
    final compactName = food.name.replaceAll(' ', '').toLowerCase();
    final matchesName = terms.every(
      (t) => compactName.contains(t.replaceAll(' ', '')),
    );
    if (matchesName) {
      return true;
    }
    if (food.barcode != null &&
        normalizedCode.isNotEmpty &&
        food.barcode == normalizedCode) {
      return true;
    }
    return false;
  }).toList();
}

/// バーコードに一致するカスタム食品を返す純粋関数。見つからなければ null。
CustomFood? findCustomFoodByBarcode(List<CustomFood> foods, String barcode) {
  final target = normalizeBarcode(barcode);
  if (target.isEmpty) {
    return null;
  }
  for (final food in foods) {
    if (food.barcode != null && normalizeBarcode(food.barcode!) == target) {
      return food;
    }
  }
  return null;
}

/// ID に一致するカスタム食品（ユーザー登録分＋定番商品プリセット）を返す。
CustomFood? findCustomFoodById(List<CustomFood> foods, String id) {
  for (final food in foods) {
    if (food.id == id) {
      return food;
    }
  }
  for (final preset in defaultProductPresets) {
    if (preset.id == id) {
      return preset;
    }
  }
  return null;
}

/// カスタム食品リストに食品を登録または更新する純粋関数（元のリストは変更しない）。
///
/// - 同じ ID の食品が既にある場合（編集）は、一覧での位置を保ったまま差し替える。
/// - 同じ ID が無い場合（新規登録）は先頭に追加する。
/// - いずれの場合も、同じバーコード（空でない場合）を持つ別レコードがあれば重複を防ぐため取り除く。
List<CustomFood> upsertCustomFoodInList(
  List<CustomFood> foods,
  CustomFood food,
) {
  final normalizedBarcode =
      food.barcode != null && food.barcode!.trim().isNotEmpty
          ? normalizeBarcode(food.barcode!)
          : null;
  final normalizedFood = CustomFood(
    id: food.id,
    name: food.name,
    caloriesPer100g: food.caloriesPer100g,
    proteinPer100g: food.proteinPer100g,
    fatPer100g: food.fatPer100g,
    carbsPer100g: food.carbsPer100g,
    barcode: normalizedBarcode,
    servingGrams: food.servingGrams,
    servingLabel: food.servingLabel,
    isPreset: food.isPreset,
  );

  bool hasSameBarcode(CustomFood existing) {
    return normalizedBarcode != null &&
        normalizedBarcode.isNotEmpty &&
        existing.barcode != null &&
        normalizeBarcode(existing.barcode!) == normalizedBarcode;
  }

  final existingIndex = foods.indexWhere((f) => f.id == normalizedFood.id);
  if (existingIndex != -1) {
    final updated = <CustomFood>[];
    for (var i = 0; i < foods.length; i++) {
      if (i == existingIndex) {
        updated.add(normalizedFood);
      } else if (!hasSameBarcode(foods[i])) {
        updated.add(foods[i]);
      }
    }
    return updated;
  }

  final updated = <CustomFood>[normalizedFood];
  for (final existing in foods) {
    if (!hasSameBarcode(existing)) {
      updated.add(existing);
    }
  }
  return updated;
}

/// 指定した ID のカスタム食品をリストから除外する純粋関数（元のリストは変更しない）。
List<CustomFood> removeCustomFoodById(List<CustomFood> foods, String id) {
  return foods.where((f) => f.id != id).toList();
}

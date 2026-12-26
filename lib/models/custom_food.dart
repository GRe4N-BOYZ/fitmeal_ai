import '../services/search_normalizer.dart';
import 'food.dart';
import 'unit_preset.dart';

/// カスタム食品登録フォームでの栄養素入力基準。
enum NutritionInputBasis {
  per100g('100gあたり'),
  perServing('1食分あたり');

  final String label;

  const NutritionInputBasis(this.label);
}

/// カスタム食品の分類カテゴリ（料理推定プリセットや手入力登録で分類する）。
enum CustomFoodCategory {
  homeDish('家庭料理'),
  eatingOut('外食'),
  product('商品');

  final String label;

  const CustomFoodCategory(this.label);

  /// 保存済みJSONの文字列から復元する。未設定・未知の値は後方互換のため「商品」とする。
  static CustomFoodCategory fromName(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return CustomFoodCategory.product;
    }
    final normalized = raw.trim();
    for (final value in CustomFoodCategory.values) {
      if (value.name == normalized || value.label == normalized) {
        return value;
      }
    }
    return CustomFoodCategory.product;
  }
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

/// 100gあたりの栄養素を 1食分あたりへ換算する純粋関数。
///
/// バーコード自動入力などで既に 100g あたりとして入力された数値を
/// フォーム上で「1食分あたり」表示へ切り替える際に使う（小数第2位で丸める）。
double convertPer100gToServing({
  required double valuePer100g,
  required double servingGrams,
}) {
  if (servingGrams <= 0) {
    throw ArgumentError.value(
      servingGrams,
      'servingGrams',
      '1食分の量は 0 より大きい値を指定してください',
    );
  }
  return (valuePer100g * servingGrams / 100 * 100).round() / 100.0;
}

/// 100gあたり栄養素の妥当性チェック上限値。
///
/// - 100g の食品中に含まれる P+F+C の合計が 100g を超えることは物理的にありえない
/// - 純粋な脂質でも 100g あたり約 900kcal（9kcal/g × 100g）が上限の目安
const double maxPlausibleMacroSumPer100g = 100.0;
const double maxPlausibleCaloriesPer100g = 900.0;

/// 100gあたり栄養素が物理的に不自然な値になっていないかを点検し、
/// 警告メッセージ一覧を返す純粋関数（問題なければ空リスト）。
///
/// 二重換算（100gあたりの値をさらに1食分基準で換算してしまう等）や誤入力を
/// ユーザーへ気づかせるためのソフト警告であり、保存自体は妨げない。
List<String> validatePer100gNutrition({
  required double caloriesPer100g,
  required double proteinPer100g,
  required double fatPer100g,
  required double carbsPer100g,
}) {
  final warnings = <String>[];
  final macroSum = proteinPer100g + fatPer100g + carbsPer100g;

  // 浮動小数点の微小誤差で境界ちょうど（100.0g / 900.0kcal）を誤検知しないよう許容差を置く
  if (macroSum > maxPlausibleMacroSumPer100g + 1e-6) {
    warnings.add(
      '100gあたりのP+F+C合計が ${macroSum.toStringAsFixed(1)}g（100g超）になっています。'
      '「100gあたり」と「1食分あたり」の基準や入力値を確認してください。',
    );
  }
  if (caloriesPer100g > maxPlausibleCaloriesPer100g + 1e-6) {
    warnings.add(
      '100gあたりのカロリーが ${caloriesPer100g.toStringAsFixed(0)}kcal（900kcal超）になっています。'
      '入力値や基準（100gあたり / 1食分あたり）が正しいか確認してください。',
    );
  }
  return warnings;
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

  /// 食品のカテゴリ（家庭料理 / 外食 / 商品）。旧データでは「商品」扱い。
  final CustomFoodCategory category;

  /// 料理名推定などで作成した推定値プリセットかどうか（旧データは false）。
  final bool isEstimated;

  /// 推定の根拠・方法などの補足メモ（任意）。
  final String? estimateNote;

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
    this.category = CustomFoodCategory.product,
    this.isEstimated = false,
    this.estimateNote,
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
    CustomFoodCategory category = CustomFoodCategory.product,
    bool isEstimated = false,
    String? estimateNote,
  }) {
    final normalizedBarcode = barcode != null && barcode.trim().isNotEmpty
        ? normalizeBarcode(barcode)
        : null;
    final cleanedNote = estimateNote != null && estimateNote.trim().isNotEmpty
        ? estimateNote.trim()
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
      category: category,
      isEstimated: isEstimated,
      estimateNote: cleanedNote,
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
    CustomFoodCategory? category,
    bool? isEstimated,
    String? estimateNote,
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
      category: category ?? this.category,
      isEstimated: isEstimated ?? this.isEstimated,
      estimateNote: estimateNote ?? this.estimateNote,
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
      'category': category.name,
      'isEstimated': isEstimated,
      if (estimateNote != null && estimateNote!.trim().isNotEmpty)
        'estimateNote': estimateNote!.trim(),
    };
  }

  factory CustomFood.fromMap(Map<String, dynamic> map) {
    final rawBarcode = map['barcode'] as String?;
    final cleanedBarcode = rawBarcode != null && rawBarcode.trim().isNotEmpty
        ? normalizeBarcode(rawBarcode)
        : null;
    final rawNote = map['estimateNote'] as String?;
    final cleanedNote = rawNote != null && rawNote.trim().isNotEmpty
        ? rawNote.trim()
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
      category: CustomFoodCategory.fromName(map['category'] as String?),
      isEstimated: map['isEstimated'] == true,
      estimateNote: cleanedNote,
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

/// カスタム食品リストを食品名（表記ゆれ・同義語対応）・バーコードで検索する純粋関数。
///
/// バーコード完全一致を最優先し、それ以外は完全一致 > 前方一致 > 部分一致の順で返す。
List<CustomFood> searchCustomFoods(List<CustomFood> foods, String query) {
  final trimmed = query.trim();
  if (trimmed.isEmpty) {
    return const [];
  }

  final normalizedCode = normalizeBarcode(trimmed);
  final scored = <({CustomFood food, int score, int index, int nameLength})>[];

  for (var i = 0; i < foods.length; i++) {
    final food = foods[i];
    final isBarcodeHit =
        food.barcode != null &&
        normalizedCode.isNotEmpty &&
        normalizeBarcode(food.barcode!) == normalizedCode;

    final nameScore = scoreSearchMatch(
      query: trimmed,
      primaryText: food.name,
      domain: SearchDomain.food,
    );

    final totalScore = isBarcodeHit ? 2000 : nameScore;
    if (totalScore != null) {
      scored.add((
        food: food,
        score: totalScore,
        index: i,
        nameLength: normalizeSearchCompact(food.name).length,
      ));
    }
  }

  scored.sort((a, b) {
    final scoreCompare = b.score.compareTo(a.score);
    if (scoreCompare != 0) {
      return scoreCompare;
    }
    final lengthCompare = a.nameLength.compareTo(b.nameLength);
    if (lengthCompare != 0) {
      return lengthCompare;
    }
    return a.index.compareTo(b.index);
  });

  return scored.map((entry) => entry.food).toList();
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
    category: food.category,
    isEstimated: food.isEstimated,
    estimateNote: food.estimateNote,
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

import 'custom_food.dart';
import 'food.dart';
import 'unit_preset.dart';

/// 外食チェーン既製品のプリセット（assets/chain_presets.json の1品目）。
///
/// 出典方針:
/// - 各チェーン公式の栄養成分表を出典とし、[source] に出典URLを保持する。
/// - 公式がカロリーのみ公表している品目（例: サイゼリヤ）は、PFCを推定値として
///   [estimated] = true と [estimateNote] を保持し、UI上で「推定」と明示する。
///
/// 栄養素の換算方針（AGENTS.md のデータ設計ルールに準拠）:
/// - [Meal] は「100gあたり栄養素 × quantity / 100」で表示時に換算する。
/// - [servingGrams] が公表されている品目（例: ケンタッキー）は 100g あたりへ換算し、
///   1食分のグラム数（[servingGrams]）で記録する。
/// - [servingGrams] が未公表（null）の品目は、既存の [Meal] 保存形式を壊さず
///   「1食分」基準で記録できるよう、内部基準量 100 = 1食分 として
///   1食分あたり栄養素をそのまま 100g 換算欄に保持する。
///   （1食分 = quantity 100、少なめ0.7 = quantity 70、多め1.3 = quantity 130）
class ChainPreset {
  /// Meal.foodId として紐付ける安定ID（JSONに id が無ければ `chain:<品目名>` を使用）。
  final String id;

  /// チェーン名を含む品目名（例: 'マクドナルド ビッグマック'）。
  final String name;

  /// 1食分あたりのエネルギー（kcal）。
  final double calories;

  /// 1食分あたりのタンパク質（g）。
  final double protein;

  /// 1食分あたりの脂質（g）。
  final double fat;

  /// 1食分あたりの炭水化物（g）。
  final double carbs;

  /// 公式公表の1食分重量（g）。未公表のチェーンでは null。
  final double? servingGrams;

  /// 出典元（公式栄養成分表等）の URL。
  final String source;

  /// 栄養素の一部または全部が推定値かどうか。
  final bool estimated;

  /// 推定値の根拠や範囲の注記（例: 'PFCは推定値（公式はカロリーのみ公表）'）。
  final String? estimateNote;

  const ChainPreset({
    required this.id,
    required this.name,
    required this.calories,
    required this.protein,
    required this.fat,
    required this.carbs,
    required this.source,
    this.servingGrams,
    this.estimated = false,
    this.estimateNote,
  });

  factory ChainPreset.fromJson(Map<String, dynamic> j) {
    final name = (j['name'] as String).trim();
    final rawId = j['id'] as String?;
    final id = (rawId != null && rawId.trim().isNotEmpty)
        ? rawId.trim()
        : 'chain:$name';

    return ChainPreset(
      id: id,
      name: name,
      calories: (j['calories'] as num).toDouble(),
      protein: (j['protein'] as num).toDouble(),
      fat: (j['fat'] as num).toDouble(),
      carbs: (j['carbs'] as num).toDouble(),
      servingGrams: (j['servingGrams'] as num?)?.toDouble(),
      source: (j['source'] ?? '') as String,
      estimated: j['estimated'] == true,
      estimateNote: j['estimateNote'] as String?,
    );
  }

  /// 品目名から抽出したチェーン名（先頭の空白より前）。
  String get chainName {
    final spaceIndex = name.indexOf(' ');
    if (spaceIndex <= 0) {
      return name;
    }
    return name.substring(0, spaceIndex);
  }

  /// UIのチェーンタブ等で表示しやすい短縮チェーン名。
  String get shortChainName {
    if (chainName == 'ケンタッキーフライドチキン') {
      return 'ケンタッキー';
    }
    return chainName;
  }

  /// チェーン名を除いたメニュー名（例: 'ビッグマック'）。
  String get menuName {
    final spaceIndex = name.indexOf(' ');
    if (spaceIndex <= 0 || spaceIndex >= name.length - 1) {
      return name;
    }
    return name.substring(spaceIndex + 1).trim();
  }

  /// 公式の1食分重量（g）を持っているかどうか。
  bool get hasServingGrams => servingGrams != null && servingGrams! > 0;

  /// Meal.quantity に保存する際の 1食分あたりの基準値。
  /// 重量ありならそのグラム数、重量なしなら 100.0（1食分 = 100）。
  double get baseQuantity => hasServingGrams ? servingGrams! : 100.0;

  /// Meal.caloriesPer100g に保存する値。
  double get caloriesPer100g => hasServingGrams
      ? convertServingToPer100g(value: calories, servingGrams: servingGrams!)
      : calories;

  /// Meal.proteinPer100g に保存する値。
  double get proteinPer100g => hasServingGrams
      ? convertServingToPer100g(value: protein, servingGrams: servingGrams!)
      : protein;

  /// Meal.fatPer100g に保存する値。
  double get fatPer100g => hasServingGrams
      ? convertServingToPer100g(value: fat, servingGrams: servingGrams!)
      : fat;

  /// Meal.carbsPer100g に保存する値。
  double get carbsPer100g => hasServingGrams
      ? convertServingToPer100g(value: carbs, servingGrams: servingGrams!)
      : carbs;

  /// 「1食分」の単位プリセット。
  UnitOption get unitOption => UnitOption(unit: '1食分', grams: baseQuantity);

  /// 食分数（例: 0.7 / 1.0 / 1.3）から Meal.quantity へ変換する。
  double quantityForServings(double servings) {
    return (baseQuantity * servings * 10).round() / 10.0;
  }

  /// Meal.quantity から食分数へ逆算する（重量なし品目の表示・編集向け）。
  double servingsForQuantity(double quantity) {
    return (quantity / baseQuantity * 100).round() / 100.0;
  }

  /// 食事追加画面で共通に扱える Food モデルへ変換する。
  Food toFood() {
    return Food(
      id: id,
      group: '外食プリセット',
      name: name,
      kcal: caloriesPer100g,
      protein: proteinPer100g,
      fat: fatPer100g,
      carbs: carbsPer100g,
    );
  }
}

import '../models/custom_food.dart';

/// 栄養成分表示の OCR 文字列から抽出した栄養素と基準情報。
class ParsedNutrition {
  final double? calories;
  final double? protein;
  final double? fat;
  final double? carbs;
  final NutritionInputBasis? basis;
  final double? servingGrams;
  final String rawText;

  const ParsedNutrition({
    this.calories,
    this.protein,
    this.fat,
    this.carbs,
    this.basis,
    this.servingGrams,
    required this.rawText,
  });

  /// いずれか1つ以上の栄養素が抽出できたかどうか。
  bool get hasAnyValue =>
      calories != null || protein != null || fat != null || carbs != null;
}

/// OCR 結果の全角英数字・記号・スペースを半角へ正規化する純粋関数。
String normalizeOcrText(String input) {
  final buffer = StringBuffer();
  for (final codeUnit in input.codeUnits) {
    if (codeUnit >= 0xFF01 && codeUnit <= 0xFF5E) {
      // 全角ASCII（！〜～）を半角へ変換
      buffer.writeCharCode(codeUnit - 0xFEE0);
    } else if (codeUnit == 0x3000) {
      // 全角スペースを半角スペースへ変換
      buffer.write(' ');
    } else {
      buffer.writeCharCode(codeUnit);
    }
  }
  return buffer
      .toString()
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      // 桁区切りカンマ（例: 1,200 kcal / 1,040kcal）は除去して数値パースできるようにする
      .replaceAllMapped(RegExp(r'(\d),(\d{3})(?!\d)'), (m) => '${m[1]}${m[2]}');
}

/// 日本語の栄養成分表示 OCR テキストからエネルギー・P・F・C・基準量を抽出する純粋関数。
///
/// 1. 同一行・直後行の「ラベル + 数値」パターンを優先して抽出する
/// 2. 2列テーブルが縦読みされた OCR 結果（ラベル一覧のあとに数値一覧が並ぶ形式）にも
///    フォールバック対応する
ParsedNutrition parseNutritionLabelText(String rawText) {
  final normalized = normalizeOcrText(rawText);
  if (normalized.trim().isEmpty) {
    return ParsedNutrition(rawText: rawText);
  }

  // 1. 基準（100gあたり / 1食分あたり）と 1食分の量(g) を推定
  NutritionInputBasis? basis;
  double? servingGrams;

  final per100Match = RegExp(
    r'100\s*(?:g|ml)\s*(?:当たり|あたり|当り)',
    caseSensitive: false,
  ).firstMatch(normalized);

  if (per100Match != null) {
    basis = NutritionInputBasis.per100g;
  } else {
    // 例: 「1食(30g)当たり」「1個(113g)あたり」「1パック 110g 当たり」「28g当たり」
    final servingWithUnitMatch = RegExp(
      r'(?:1食(?:分)?|1個|1本|1袋|1パック|1杯|1切れ|1枚|1缶|1瓶)\s*'
      r'\(?\s*(\d+(?:\.\d+)?)\s*(?:g|ml)\s*\)?\s*(?:当たり|あたり|当り)?',
      caseSensitive: false,
    ).firstMatch(normalized);

    final genericGramsBasisMatch = RegExp(
      r'(\d+(?:\.\d+)?)\s*(?:g|ml)\s*(?:当たり|あたり|当り)',
      caseSensitive: false,
    ).firstMatch(normalized);

    final match = servingWithUnitMatch ?? genericGramsBasisMatch;
    if (match != null) {
      final parsedGrams = double.tryParse(match.group(1) ?? '');
      if (parsedGrams != null && parsedGrams > 0) {
        if (parsedGrams == 100.0) {
          basis = NutritionInputBasis.per100g;
        } else {
          basis = NutritionInputBasis.perServing;
          servingGrams = parsedGrams;
        }
      }
    }
  }

  // 2. ラベル直後に数値が続く通常パターンを抽出
  var calories = _extractCaloriesInline(normalized);
  var protein = _extractGramNutrientInline(
    normalized,
    r'(?:たんぱく質|タンパク質|蛋白質|たんばく質|protein)',
  );
  var fat = _extractGramNutrientInline(
    normalized,
    r'(?:脂質|fat)',
  );
  var carbs = _extractGramNutrientInline(
    normalized,
    r'(?:炭水化物|carbohydrates?)',
  );

  // 3. 未取得項目がある場合は、2列テーブル縦読み（ラベル列→数値列）を試す
  if (calories == null || protein == null || fat == null || carbs == null) {
    final columnar = _extractFromColumnarLayout(normalized);
    calories ??= columnar['calories'];
    protein ??= columnar['protein'];
    fat ??= columnar['fat'];
    carbs ??= columnar['carbs'];
  }

  return ParsedNutrition(
    calories: calories,
    protein: protein,
    fat: fat,
    carbs: carbs,
    basis: basis,
    servingGrams: servingGrams,
    rawText: rawText,
  );
}

/// エネルギー（kcal）のインライン抽出。
/// 「エネルギー 502kJ (120kcal)」のように kJ が先に来る表記でも kcal 側を拾う。
double? _extractCaloriesInline(String text) {
  final kjThenKcal = RegExp(
    r'(?:エネルギー|熱量|カロリー|energy)[^\n\d]{0,12}'
    r'\d+(?:\.\d+)?\s*kJ[^\n\d]{0,8}(\d+(?:\.\d+)?)\s*(?:kcal|㎉)',
    caseSensitive: false,
  ).firstMatch(text);
  if (kjThenKcal != null) {
    return double.tryParse(kjThenKcal.group(1) ?? '');
  }

  // 同一行、またはラベルの直後に改行を1つ挟んだ数値に対応
  final direct = RegExp(
    r'(?:エネルギー|熱量|カロリー|energy)[\s:・\-]*(?:\n[\s:・\-]*)?'
    r'(\d+(?:\.\d+)?)\s*(?:kcal|㎉)?',
    caseSensitive: false,
  ).firstMatch(text);
  if (direct != null) {
    return double.tryParse(direct.group(1) ?? '');
  }
  return null;
}

/// たんぱく質・脂質・炭水化物（g）のインライン抽出。
double? _extractGramNutrientInline(String text, String labelPattern) {
  final match = RegExp(
    '$labelPattern'
    r'[\s:・\-]*(?:\n[\s:・\-]*)?(\d+(?:\.\d+)?)\s*(?:g)?',
    caseSensitive: false,
  ).firstMatch(text);
  if (match == null) {
    return null;
  }
  return double.tryParse(match.group(1) ?? '');
}

/// 成分表示の表が「左列（ラベル）→右列（数値）」の順で縦読みされた場合の補助抽出。
Map<String, double> _extractFromColumnarLayout(String text) {
  final lines = text
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();

  final labels = <String>[];
  final values = <double>[];

  for (final line in lines) {
    final labelKey = _classifyLabelOnlyLine(line);
    if (labelKey != null) {
      labels.add(labelKey);
      continue;
    }

    // 数値のみの行（例: "120kcal", "22.5g", "1.8"）を収集
    final valueMatch = RegExp(
      r'^(\d+(?:\.\d+)?)\s*(?:kcal|㎉|g|mg)?$',
      caseSensitive: false,
    ).firstMatch(line);
    if (valueMatch != null && labels.isNotEmpty) {
      final parsed = double.tryParse(valueMatch.group(1) ?? '');
      if (parsed != null) {
        values.add(parsed);
      }
    }
  }

  if (labels.length < 2 || values.length < labels.length) {
    return const {};
  }

  final mapped = <String, double>{};
  for (var i = 0; i < labels.length && i < values.length; i++) {
    final key = labels[i];
    if (key != 'other' && !mapped.containsKey(key)) {
      mapped[key] = values[i];
    }
  }
  return mapped;
}

/// 数値を含まないラベル行を分類する（食塩相当量なども位置合わせのため 'other' で保持）。
String? _classifyLabelOnlyLine(String line) {
  if (RegExp(r'\d').hasMatch(line)) {
    return null;
  }
  final lower = line.toLowerCase();
  if (RegExp(r'^(?:エネルギー|熱量|カロリー|energy)$').hasMatch(lower)) {
    return 'calories';
  }
  if (RegExp(r'^(?:たんぱく質|タンパク質|蛋白質|たんばく質|protein)$').hasMatch(lower)) {
    return 'protein';
  }
  if (RegExp(r'^(?:脂質|fat)$').hasMatch(lower)) {
    return 'fat';
  }
  if (RegExp(r'^(?:炭水化物|carbohydrates?)$').hasMatch(lower)) {
    return 'carbs';
  }
  if (RegExp(r'^(?:食塩相当量|ナトリウム|糖質|食物繊維|飽和脂肪酸)$').hasMatch(lower)) {
    return 'other';
  }
  return null;
}

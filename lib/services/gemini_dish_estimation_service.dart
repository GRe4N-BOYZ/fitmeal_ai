import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/custom_food.dart';
import '../models/dish_estimation.dart';

/// Gemini API へのリクエスト用プロンプトを組み立てる純粋関数。
String buildGeminiDishEstimationPrompt(String dishName) {
  final cleaned = dishName.trim();
  return '''
あなたは日本の栄養学に詳しい管理栄養士です。
以下の料理名について、日本の一般的な1人前あたりの栄養素を推定し、JSONオブジェクトのみを返してください。

料理名: $cleaned

必ず以下のキーを含む有効なJSONのみを返してください（マークダウン装飾や補足文は不要です）:
{
  "dishName": "料理名",
  "category": "homeDish" または "eatingOut" または "product",
  "servingLabel": "1人前" などの単位,
  "servingGrams": 1人前の目安重量(数値・g),
  "calories": 1人前のエネルギー(数値・kcal),
  "protein": 1人前のタンパク質(数値・g),
  "fat": 1人前の脂質(数値・g),
  "carbs": 1人前の炭水化物(数値・g),
  "rationale": "推定の根拠を日本語で簡潔に1〜2文",
  "ingredients": [
    {"name": "主な材料名", "grams": 目安重量(数値・g)}
  ]
}
''';
}

/// Gemini API の generateContent レスポンス本文（JSON文字列）をパースする純粋関数。
///
/// レスポンス形式が不正・必須栄養素が欠落・負数などの場合は null を返す。
DishEstimationResult? parseGeminiDishEstimationResponse(
  String responseBody, {
  required String fallbackDishName,
  CustomFoodCategory fallbackCategory = CustomFoodCategory.eatingOut,
}) {
  final dynamic decoded;
  try {
    decoded = jsonDecode(responseBody);
  } catch (_) {
    return null;
  }

  if (decoded is! Map<String, dynamic>) {
    return null;
  }

  final candidates = decoded['candidates'];
  if (candidates is! List || candidates.isEmpty) {
    return null;
  }

  final firstCandidate = candidates.first;
  if (firstCandidate is! Map<String, dynamic>) {
    return null;
  }

  final content = firstCandidate['content'];
  if (content is! Map<String, dynamic>) {
    return null;
  }

  final parts = content['parts'];
  if (parts is! List || parts.isEmpty) {
    return null;
  }

  final buffer = StringBuffer();
  for (final part in parts) {
    if (part is Map<String, dynamic> && part['text'] is String) {
      buffer.write(part['text'] as String);
    }
  }

  final rawText = buffer.toString().trim();
  if (rawText.isEmpty) {
    return null;
  }

  return parseGeminiDishJsonText(
    rawText,
    fallbackDishName: fallbackDishName,
    fallbackCategory: fallbackCategory,
  );
}

/// Gemini の出力テキスト（素のJSONまたは ```json ... ``` 囲み）を推定結果へパースする純粋関数。
DishEstimationResult? parseGeminiDishJsonText(
  String rawText, {
  required String fallbackDishName,
  CustomFoodCategory fallbackCategory = CustomFoodCategory.eatingOut,
}) {
  final jsonSlice = _extractJsonObjectSlice(rawText);
  if (jsonSlice == null) {
    return null;
  }

  final dynamic decoded;
  try {
    decoded = jsonDecode(jsonSlice);
  } catch (_) {
    return null;
  }

  if (decoded is! Map<String, dynamic>) {
    return null;
  }

  final calories = _parseNonNegativeDouble(decoded['calories']);
  final protein = _parseNonNegativeDouble(decoded['protein']);
  final fat = _parseNonNegativeDouble(decoded['fat']);
  final carbs = _parseNonNegativeDouble(decoded['carbs']);
  if (calories == null || protein == null || fat == null || carbs == null) {
    return null;
  }

  final ingredients = <EstimatedIngredient>[];
  final rawIngredients = decoded['ingredients'];
  if (rawIngredients is List) {
    for (final item in rawIngredients) {
      if (item is! Map<String, dynamic>) {
        continue;
      }
      final name = (item['name'] ?? '').toString().trim();
      final grams = _parsePositiveDouble(item['grams']);
      if (name.isEmpty || grams == null) {
        continue;
      }
      ingredients.add(
        EstimatedIngredient(
          name: name,
          grams: _round1(grams),
          calories: _parseNonNegativeDouble(item['calories']),
          protein: _parseNonNegativeDouble(item['protein']),
          fat: _parseNonNegativeDouble(item['fat']),
          carbs: _parseNonNegativeDouble(item['carbs']),
        ),
      );
    }
  }

  final ingredientsTotalGrams = ingredients.fold<double>(
    0,
    (sum, item) => sum + item.grams,
  );
  final parsedServingGrams = _parsePositiveDouble(decoded['servingGrams']);
  final servingGrams = parsedServingGrams ??
      (ingredientsTotalGrams > 0 ? ingredientsTotalGrams : 300.0);

  final rawDishName = (decoded['dishName'] ?? '').toString().trim();
  final dishName = rawDishName.isNotEmpty
      ? rawDishName
      : fallbackDishName.trim();

  final rawServingLabel = (decoded['servingLabel'] ?? '').toString().trim();
  final servingLabel = rawServingLabel.isNotEmpty ? rawServingLabel : '1人前';

  final rawCategory = decoded['category']?.toString();
  final category = rawCategory != null && rawCategory.trim().isNotEmpty
      ? CustomFoodCategory.fromName(rawCategory)
      : fallbackCategory;

  final rawRationale = (decoded['rationale'] ?? '').toString().trim();
  final rationale = rawRationale.isNotEmpty
      ? rawRationale
      : 'Gemini AI により料理名から1人前の栄養素を推定しました。';

  return DishEstimationResult(
    dishName: dishName.isEmpty ? '料理' : dishName,
    servingGrams: _round1(servingGrams),
    servingLabel: servingLabel,
    calories: _round1(calories),
    protein: _round1(protein),
    fat: _round1(fat),
    carbs: _round1(carbs),
    category: category,
    source: DishEstimationSource.geminiApi,
    matchedTemplateName: 'Gemini AI',
    rationale: rationale,
    ingredients: ingredients,
  );
}

/// コードフェンスや余分な前後文が混じった出力から最初の JSON オブジェクト部分を切り出す。
String? _extractJsonObjectSlice(String raw) {
  final stripped = raw
      .replaceAll(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*```$'), '')
      .trim();

  final start = stripped.indexOf('{');
  final end = stripped.lastIndexOf('}');
  if (start == -1 || end == -1 || end <= start) {
    return null;
  }
  return stripped.substring(start, end + 1);
}

double? _parseNonNegativeDouble(dynamic value) {
  final parsed = _parseDouble(value);
  if (parsed == null || parsed.isNaN || parsed.isInfinite || parsed < 0) {
    return null;
  }
  return parsed;
}

double? _parsePositiveDouble(dynamic value) {
  final parsed = _parseDouble(value);
  if (parsed == null || parsed.isNaN || parsed.isInfinite || parsed <= 0) {
    return null;
  }
  return parsed;
}

double? _parseDouble(dynamic value) {
  if (value is num) {
    return value.toDouble();
  }
  if (value is String) {
    return double.tryParse(value.trim());
  }
  return null;
}

double _round1(double value) => (value * 10).round() / 10.0;

/// Gemini API へ料理名を送信して1人前の栄養素と根拠をJSONで取得するサービス。
///
/// - APIキーはURLクエリではなく `x-goog-api-key` ヘッダーで送信し、例外メッセージやログへ一切出さない。
/// - テスト時に通信を差し替えられるよう [http.Client] を外部から注入可能にしている。
class GeminiDishEstimationService {
  static const String defaultModel = 'gemini-2.5-flash';
  static const String _baseUrl =
      'https://generativelanguage.googleapis.com/v1beta/models';

  final http.Client _client;
  final bool _ownsClient;
  final String model;

  GeminiDishEstimationService({
    http.Client? client,
    this.model = defaultModel,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  /// 料理名から Gemini API で1人前の栄養素・根拠を推定する。
  ///
  /// APIキーが空または料理名が空の場合は通信を行わず null を返す。
  /// HTTPエラー・タイムアウト時は例外を送出する（例外メッセージにキーを含めない）。
  Future<DishEstimationResult?> estimateDish({
    required String dishName,
    required String apiKey,
    CustomFoodCategory fallbackCategory = CustomFoodCategory.eatingOut,
  }) async {
    final cleanedDish = dishName.trim();
    final cleanedKey = apiKey.trim();
    if (cleanedDish.isEmpty || cleanedKey.isEmpty) {
      return null;
    }

    final uri = Uri.parse('$_baseUrl/$model:generateContent');
    final requestBody = jsonEncode({
      'contents': [
        {
          'parts': [
            {'text': buildGeminiDishEstimationPrompt(cleanedDish)},
          ],
        },
      ],
      'generationConfig': {
        'temperature': 0.2,
        'responseMimeType': 'application/json',
      },
    });

    final response = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': cleanedKey,
          },
          body: requestBody,
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw Exception('Gemini API error: HTTP ${response.statusCode}');
    }

    return parseGeminiDishEstimationResponse(
      response.body,
      fallbackDishName: cleanedDish,
      fallbackCategory: fallbackCategory,
    );
  }

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }
}

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/custom_food.dart';

/// Open Food Facts API から取得した商品情報（栄養素は 100g あたり）。
class OpenFoodFactsProduct {
  final String barcode;
  final String name;
  final double? caloriesPer100g;
  final double? proteinPer100g;
  final double? fatPer100g;
  final double? carbsPer100g;
  final double? servingGrams;

  const OpenFoodFactsProduct({
    required this.barcode,
    required this.name,
    this.caloriesPer100g,
    this.proteinPer100g,
    this.fatPer100g,
    this.carbsPer100g,
    this.servingGrams,
  });
}

/// Open Food Facts API v2 の JSON レスポンスをパースする純粋関数。
///
/// 商品が存在しない場合（status != 1）や不正な JSON の場合は null を返す。
OpenFoodFactsProduct? parseOpenFoodFactsResponse(
  String jsonBody, {
  String? fallbackBarcode,
}) {
  final dynamic decoded;
  try {
    decoded = jsonDecode(jsonBody);
  } catch (_) {
    return null;
  }

  if (decoded is! Map<String, dynamic>) {
    return null;
  }

  final status = decoded['status'];
  if (status != 1) {
    return null;
  }

  final product = decoded['product'];
  if (product is! Map<String, dynamic>) {
    return null;
  }

  final codeRaw = (decoded['code'] ?? product['code'] ?? fallbackBarcode)
      ?.toString();
  final barcode = codeRaw != null ? normalizeBarcode(codeRaw) : '';

  final name = _firstNonEmptyString([
    product['product_name_ja'],
    product['product_name'],
    product['generic_name_ja'],
    product['generic_name'],
  ]);

  final nutriments = product['nutriments'] is Map<String, dynamic>
      ? product['nutriments'] as Map<String, dynamic>
      : const <String, dynamic>{};

  // *_serving のみ存在する商品の 100g 換算に使うため、先に 1食分の量(g) を抽出する
  final servingGrams = _extractServingGrams(product);

  // nutriments の *_100g がある場合はそのまま採用して一切換算しない（二重換算防止）。
  // *_100g が無く *_serving しか無い場合のみ servingGrams で1回だけ 100g 換算する。
  final calories = _extractCaloriesPer100g(
    nutriments,
    nutritionDataPer: product['nutrition_data_per']?.toString(),
    servingGrams: servingGrams,
  );
  final protein = _extractNutrientPer100g(
    nutriments,
    per100gKey: 'proteins_100g',
    perServingKey: 'proteins_serving',
    servingGrams: servingGrams,
  );
  final fat = _extractNutrientPer100g(
    nutriments,
    per100gKey: 'fat_100g',
    perServingKey: 'fat_serving',
    servingGrams: servingGrams,
  );
  final carbs = _extractNutrientPer100g(
    nutriments,
    per100gKey: 'carbohydrates_100g',
    perServingKey: 'carbohydrates_serving',
    servingGrams: servingGrams,
  );

  // 商品名も栄養素も一切取れない空レコードは未ヒット扱いにする
  if (name.isEmpty &&
      calories == null &&
      protein == null &&
      fat == null &&
      carbs == null) {
    return null;
  }

  return OpenFoodFactsProduct(
    barcode: barcode,
    name: name,
    caloriesPer100g: calories,
    proteinPer100g: protein,
    fatPer100g: fat,
    carbsPer100g: carbs,
    servingGrams: servingGrams,
  );
}

String _firstNonEmptyString(List<dynamic> candidates) {
  for (final candidate in candidates) {
    if (candidate is String && candidate.trim().isNotEmpty) {
      return candidate.trim();
    }
  }
  return '';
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

/// nutriments から指定栄養素の 100g あたり値を取得する。
///
/// `*_100g` が存在する場合は換算せずそのまま返し、
/// `*_100g` が無く `*_serving` のみ存在する場合に限り `servingGrams` で1回だけ 100g 換算する。
double? _extractNutrientPer100g(
  Map<String, dynamic> nutriments, {
  required String per100gKey,
  required String perServingKey,
  required double? servingGrams,
}) {
  final per100g = _parseDouble(nutriments[per100gKey]);
  if (per100g != null) {
    return per100g;
  }

  final perServing = _parseDouble(nutriments[perServingKey]);
  if (perServing != null && servingGrams != null && servingGrams > 0) {
    return convertServingToPer100g(
      value: perServing,
      servingGrams: servingGrams,
    );
  }
  return null;
}

/// nutriments から 100g あたりのカロリー（kcal）を取得する。
///
/// 優先順位:
/// 1. `energy-kcal_100g`（そのまま使用・換算しない）
/// 2. `energy-kj_100g` / `energy_100g`（100gあたりの kJ→kcal 換算のみ）
/// 3. `energy-kcal_serving`（*_100g が無い場合のみ servingGrams で1回だけ 100g 換算）
/// 4. `energy-kj_serving` / `energy_serving`（*_100g が無い場合のみ kJ→kcal と 100g 換算を1回だけ実施）
/// 5. サフィックス無しの `energy-kcal`（補助フォールバック）
double? _extractCaloriesPer100g(
  Map<String, dynamic> nutriments, {
  required String? nutritionDataPer,
  required double? servingGrams,
}) {
  final kcal100g = _parseDouble(nutriments['energy-kcal_100g']);
  if (kcal100g != null) {
    return kcal100g;
  }

  final kj100g =
      _parseDouble(nutriments['energy-kj_100g']) ??
      _parseDouble(nutriments['energy_100g']);
  if (kj100g != null) {
    return (kj100g / 4.184 * 10).round() / 10.0;
  }

  if (servingGrams != null && servingGrams > 0) {
    final kcalServing = _parseDouble(nutriments['energy-kcal_serving']);
    if (kcalServing != null) {
      return convertServingToPer100g(
        value: kcalServing,
        servingGrams: servingGrams,
      );
    }

    final kjServing =
        _parseDouble(nutriments['energy-kj_serving']) ??
        _parseDouble(nutriments['energy_serving']);
    if (kjServing != null) {
      return ((kjServing / 4.184) * 100 / servingGrams * 10).round() / 10.0;
    }
  }

  final rawKcal = _parseDouble(nutriments['energy-kcal']);
  if (rawKcal != null) {
    if (nutritionDataPer?.trim().toLowerCase() == 'serving') {
      if (servingGrams != null && servingGrams > 0) {
        return convertServingToPer100g(
          value: rawKcal,
          servingGrams: servingGrams,
        );
      }
      return null;
    }
    return rawKcal;
  }

  return null;
}

double? _extractServingGrams(Map<String, dynamic> product) {
  final direct = _parseDouble(product['serving_quantity']);
  if (direct != null && direct > 0) {
    return direct;
  }

  final servingSize = product['serving_size'];
  if (servingSize is String && servingSize.trim().isNotEmpty) {
    final match = RegExp(
      r'(\d+(?:\.\d+)?)\s*(?:g|ml)\b',
      caseSensitive: false,
    ).firstMatch(servingSize);
    if (match != null) {
      final parsed = double.tryParse(match.group(1) ?? '');
      if (parsed != null && parsed > 0) {
        return parsed;
      }
    }
  }
  return null;
}

/// Open Food Facts API v2 へバーコード問い合わせを行うサービス。
class OpenFoodFactsService {
  static const String _baseUrl =
      'https://world.openfoodfacts.org/api/v2/product';

  final http.Client _client;
  final bool _ownsClient;

  OpenFoodFactsService({http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  /// JANコード等のバーコードから商品情報を取得する。
  /// 商品が見つからない場合は null を返す。通信エラー時は例外を送出する。
  Future<OpenFoodFactsProduct?> fetchProduct(String barcode) async {
    final code = normalizeBarcode(barcode);
    if (code.isEmpty) {
      return null;
    }

    final uri = Uri.parse('$_baseUrl/$code.json');
    final response = await _client
        .get(
          uri,
          headers: const {
            'User-Agent': 'FitMealAI/1.0 (Flutter)',
            'Accept': 'application/json',
          },
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode == 404) {
      return null;
    }
    if (response.statusCode != 200) {
      throw Exception('Open Food Facts API error: ${response.statusCode}');
    }

    return parseOpenFoodFactsResponse(response.body, fallbackBarcode: code);
  }

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }
}

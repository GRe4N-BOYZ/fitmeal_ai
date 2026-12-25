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

  // kcal を優先し、無ければ kJ 表記から kcal へ換算する（1 kcal ≒ 4.184 kJ）
  double? calories =
      _parseDouble(nutriments['energy-kcal_100g']) ??
      _parseDouble(nutriments['energy-kcal']);
  if (calories == null) {
    final energyKj =
        _parseDouble(nutriments['energy-kj_100g']) ??
        _parseDouble(nutriments['energy_100g']);
    if (energyKj != null) {
      calories = (energyKj / 4.184 * 10).round() / 10.0;
    }
  }

  final protein = _parseDouble(nutriments['proteins_100g']);
  final fat = _parseDouble(nutriments['fat_100g']);
  final carbs = _parseDouble(nutriments['carbohydrates_100g']);

  final servingGrams = _extractServingGrams(product);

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

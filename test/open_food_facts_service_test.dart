import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:fitmeal_ai/services/open_food_facts_service.dart';

void main() {
  group('parseOpenFoodFactsResponse（APIレスポンスのパース）', () {
    test('日本語商品名と100gあたり栄養素・1食分量を正しくパースできる', () {
      final body = jsonEncode({
        'code': '4902777302102',
        'status': 1,
        'product': {
          'product_name_ja': 'ザバス ホエイプロテイン100 リッチショコラ味',
          'product_name': 'SAVAS Whey Protein 100',
          'serving_quantity': '28',
          'serving_size': '28 g',
          'nutriments': {
            'energy-kcal_100g': 396,
            'proteins_100g': 70.0,
            'fat_100g': 5.4,
            'carbohydrates_100g': 16.8,
          },
        },
      });

      final product = parseOpenFoodFactsResponse(body);
      expect(product, isNotNull);
      expect(product!.barcode, '4902777302102');
      expect(product.name, 'ザバス ホエイプロテイン100 リッチショコラ味');
      expect(product.caloriesPer100g, 396.0);
      expect(product.proteinPer100g, 70.0);
      expect(product.fatPer100g, 5.4);
      expect(product.carbsPer100g, 16.8);
      expect(product.servingGrams, 28.0);
    });

    test('energy-kcal が無い場合は kJ 表記から kcal へ換算し、serving_size 文字列からも量を抽出する', () {
      final body = jsonEncode({
        'code': '4901234567890',
        'status': 1,
        'product': {
          'product_name': 'Greek Yogurt Plain',
          'serving_size': '1 cup (113g)',
          'nutriments': {
            'energy_100g': 268,
            'proteins_100g': 10.6,
            'fat_100g': 0.0,
            'carbohydrates_100g': 4.6,
          },
        },
      });

      final product = parseOpenFoodFactsResponse(body);
      expect(product, isNotNull);
      expect(product!.name, 'Greek Yogurt Plain');
      // 268 kJ / 4.184 ≒ 64.1 kcal
      expect(product.caloriesPer100g, closeTo(64.1, 0.1));
      expect(product.servingGrams, 113.0);
    });

    test('status != 1（商品未登録）や不正な JSON では null を返す', () {
      final notFound = jsonEncode({
        'code': '4900000000000',
        'status': 0,
        'status_verbose': 'product not found',
      });
      expect(parseOpenFoodFactsResponse(notFound), isNull);
      expect(parseOpenFoodFactsResponse('not json'), isNull);
      expect(parseOpenFoodFactsResponse('[]'), isNull);
    });
  });

  group('OpenFoodFactsService（MockClient による HTTP 検証）', () {
    test('200 OK で商品ヒット時に OpenFoodFactsProduct を返す', () async {
      late Uri requestedUri;
      final client = MockClient((request) async {
        requestedUri = request.url;
        return http.Response(
          jsonEncode({
            'code': '4902720123456',
            'status': 1,
            'product': {
              'product_name_ja': 'オイコス プレーン無糖',
              'serving_quantity': 113,
              'nutriments': {
                'energy-kcal_100g': 63.7,
                'proteins_100g': 10.6,
                'fat_100g': 0.0,
                'carbohydrates_100g': 4.6,
              },
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final service = OpenFoodFactsService(client: client);
      final result = await service.fetchProduct('4902720-123456');

      expect(
        requestedUri.toString(),
        'https://world.openfoodfacts.org/api/v2/product/4902720123456.json',
      );
      expect(result, isNotNull);
      expect(result!.name, 'オイコス プレーン無糖');
      expect(result.proteinPer100g, 10.6);
    });

    test('404 または status 0 の場合は null を返す', () async {
      final client = MockClient((_) async => http.Response('{}', 404));
      final service = OpenFoodFactsService(client: client);

      expect(await service.fetchProduct('4900000000000'), isNull);
    });

    test('500 等のサーバーエラー時は例外を送出する', () async {
      final client = MockClient((_) async => http.Response('error', 500));
      final service = OpenFoodFactsService(client: client);

      expect(
        () => service.fetchProduct('4902720123456'),
        throwsException,
      );
    });
  });
}

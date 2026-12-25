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

    test(
      '回帰: バーコード4571401995074相当で *_100g と *_serving の両方がある場合は *_100g をそのまま使い二重換算しない',
      () {
        final body = jsonEncode({
          'code': '4571401995074',
          'status': 1,
          'product': {
            'product_name_ja': '100%ナチュラルミセルミックスプロテイン MXPミルクチョコレート味',
            'serving_quantity': 40,
            'serving_size': '40 g',
            'nutrition_data_per': '100g',
            'nutriments': {
              'energy-kcal': 352.5,
              'energy-kcal_100g': 352.5,
              'energy-kcal_serving': 141,
              'energy-kj_100g': 1540.25,
              'energy-kj_serving': 616,
              'proteins': 56,
              'proteins_100g': 56,
              'proteins_serving': 22.4,
              'fat': 2,
              'fat_100g': 2,
              'fat_serving': 0.8,
              'carbohydrates': 30.25,
              'carbohydrates_100g': 30.25,
              'carbohydrates_serving': 12.1,
            },
          },
        });

        final product = parseOpenFoodFactsResponse(body);
        expect(product, isNotNull);
        expect(product!.barcode, '4571401995074');
        expect(product.servingGrams, 40.0);
        // 2.5倍の二重換算（881.25 / 140 / 5 / 75.63）にならず、正しい100gあたり値がそのまま返る
        expect(product.caloriesPer100g, 352.5);
        expect(product.proteinPer100g, 56.0);
        expect(product.fatPer100g, 2.0);
        expect(product.carbsPer100g, 30.25);
      },
    );

    test('*_100g が無く *_serving のみ存在する場合は serving_size で1回だけ100g換算する', () {
      final body = jsonEncode({
        'code': '4571401995074',
        'status': 1,
        'product': {
          'product_name_ja': 'ミセルミックスプロテイン',
          'serving_size': '40 g',
          'nutrition_data_per': 'serving',
          'nutriments': {
            'energy-kcal_serving': 141,
            'proteins_serving': 22.4,
            'fat_serving': 0.8,
            'carbohydrates_serving': 12.1,
          },
        },
      });

      final product = parseOpenFoodFactsResponse(body);
      expect(product, isNotNull);
      expect(product!.servingGrams, 40.0);
      expect(product.caloriesPer100g, 352.5);
      expect(product.proteinPer100g, 56.0);
      expect(product.fatPer100g, 2.0);
      expect(product.carbsPer100g, 30.25);
    });

    test('*_serving のみで serving_size が不明な場合は誤換算せず栄養素を null にする', () {
      final body = jsonEncode({
        'code': '4571401995074',
        'status': 1,
        'product': {
          'product_name_ja': 'ミセルミックスプロテイン',
          'nutrition_data_per': 'serving',
          'nutriments': {
            'energy-kcal_serving': 141,
            'proteins_serving': 22.4,
            'fat_serving': 0.8,
            'carbohydrates_serving': 12.1,
          },
        },
      });

      final product = parseOpenFoodFactsResponse(body);
      expect(product, isNotNull);
      expect(product!.name, 'ミセルミックスプロテイン');
      expect(product.caloriesPer100g, isNull);
      expect(product.proteinPer100g, isNull);
      expect(product.fatPer100g, isNull);
      expect(product.carbsPer100g, isNull);
    });

    test('energy-kj_serving のみ存在する場合も kJ→kcal と 100g換算を1回だけ行う', () {
      final body = jsonEncode({
        'code': '4901234567899',
        'status': 1,
        'product': {
          'product_name_ja': 'テスト商品',
          'serving_size': '40g',
          'nutriments': {
            'energy-kj_serving': 590,
            'proteins_serving': 22.4,
          },
        },
      });

      final product = parseOpenFoodFactsResponse(body);
      expect(product, isNotNull);
      // 590 kJ / 4.184 * (100 / 40) ≒ 352.5 kcal
      expect(product!.caloriesPer100g, closeTo(352.5, 0.1));
      expect(product.proteinPer100g, 56.0);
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

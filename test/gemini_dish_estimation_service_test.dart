import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/models/custom_food.dart';
import 'package:fitmeal_ai/models/dish_estimation.dart';
import 'package:fitmeal_ai/services/gemini_dish_estimation_service.dart';
import 'package:fitmeal_ai/services/gemini_settings_storage.dart';

void main() {
  group('parseGeminiDishEstimationResponse（純粋関数パース）', () {
    test('標準的な Gemini API レスポンスから1人前のカロリー・PFC・根拠・内訳をパースできる', () {
      final responseBody = jsonEncode({
        'candidates': [
          {
            'content': {
              'parts': [
                {
                  'text': jsonEncode({
                    'dishName': 'トリュフ香るカルボナーラ',
                    'category': 'eatingOut',
                    'servingLabel': '1人前',
                    'servingGrams': 360,
                    'calories': 780,
                    'protein': 26.5,
                    'fat': 36.2,
                    'carbs': 84.0,
                    'rationale': 'パスタ乾麺100g、ベーコン、卵黄、生クリーム、チーズから1人前を概算しました。',
                    'ingredients': [
                      {'name': 'スパゲッティ（ゆで）', 'grams': 240},
                      {'name': 'ベーコン', 'grams': 40},
                      {'name': '生クリーム・卵黄', 'grams': 80},
                    ],
                  }),
                },
              ],
            },
          },
        ],
      });

      final result = parseGeminiDishEstimationResponse(
        responseBody,
        fallbackDishName: 'カルボナーラ',
      );
      expect(result, isNotNull);
      expect(result!.dishName, 'トリュフ香るカルボナーラ');
      expect(result.category, CustomFoodCategory.eatingOut);
      expect(result.servingLabel, '1人前');
      expect(result.servingGrams, 360.0);
      expect(result.calories, 780.0);
      expect(result.protein, 26.5);
      expect(result.fat, 36.2);
      expect(result.carbs, 84.0);
      expect(result.source, DishEstimationSource.geminiApi);
      expect(result.rationale, contains('パスタ乾麺100g'));
      expect(result.ingredients.length, 3);
      expect(result.ingredients.first.name, 'スパゲッティ（ゆで）');
      expect(result.ingredients.first.grams, 240.0);
    });

    test('コードフェンス付きテキストや文字列数値・servingGrams省略でも安全にパースできる', () {
      final fenced = '''
```json
{
  "calories": "620",
  "protein": "22.4",
  "fat": "18.5",
  "carbs": "88.0",
  "rationale": "一般的な1人前の分量から推定",
  "ingredients": [
    {"name": "ごはん", "grams": 220},
    {"name": "鶏もも肉", "grams": 100}
  ]
}
```
''';
      final responseBody = jsonEncode({
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': fenced},
              ],
            },
          },
        ],
      });

      final result = parseGeminiDishEstimationResponse(
        responseBody,
        fallbackDishName: '海南鶏飯',
        fallbackCategory: CustomFoodCategory.homeDish,
      );
      expect(result, isNotNull);
      expect(result!.dishName, '海南鶏飯');
      expect(result.category, CustomFoodCategory.homeDish);
      // servingGrams 未指定時は ingredients のグラム合計（320g）で補完される
      expect(result.servingGrams, 320.0);
      expect(result.calories, 620.0);
      expect(result.protein, 22.4);
      expect(result.fat, 18.5);
      expect(result.carbs, 88.0);
    });

    test('不正なJSON・必須栄養素欠落・負数・空candidatesでは null を返す', () {
      expect(
        parseGeminiDishEstimationResponse(
          'invalid json',
          fallbackDishName: '料理',
        ),
        isNull,
      );
      expect(
        parseGeminiDishEstimationResponse(
          jsonEncode({'candidates': []}),
          fallbackDishName: '料理',
        ),
        isNull,
      );

      final missingMacros = jsonEncode({
        'candidates': [
          {
            'content': {
              'parts': [
                {
                  'text': jsonEncode({'calories': 500}),
                },
              ],
            },
          },
        ],
      });
      expect(
        parseGeminiDishEstimationResponse(
          missingMacros,
          fallbackDishName: '料理',
        ),
        isNull,
      );

      final negativeValues = jsonEncode({
        'candidates': [
          {
            'content': {
              'parts': [
                {
                  'text': jsonEncode({
                    'calories': -100,
                    'protein': 10,
                    'fat': 10,
                    'carbs': 10,
                  }),
                },
              ],
            },
          },
        ],
      });
      expect(
        parseGeminiDishEstimationResponse(
          negativeValues,
          fallbackDishName: '料理',
        ),
        isNull,
      );
    });
  });

  group('GeminiDishEstimationService（MockClient による HTTP 検証）', () {
    test('ヘッダー x-goog-api-key で送信し、URLクエリにキーを含めずに推定結果を返す', () async {
      late http.Request capturedRequest;
      final mockClient = MockClient((request) async {
        capturedRequest = request;
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text': jsonEncode({
                        'dishName': 'スープカレー',
                        'category': 'eatingOut',
                        'servingGrams': 450,
                        'calories': 640,
                        'protein': 28,
                        'fat': 22,
                        'carbs': 82,
                        'rationale': '骨付きチキン、素揚げ野菜、ごはん200gを想定して概算。',
                      }),
                    },
                  ],
                },
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final service = GeminiDishEstimationService(client: mockClient);
      const dummyKey = 'dummy-test-placeholder';
      final result = await service.estimateDish(
        dishName: 'スープカレー',
        apiKey: dummyKey,
      );

      expect(capturedRequest.method, 'POST');
      expect(capturedRequest.url.queryParameters, isEmpty);
      expect(capturedRequest.url.toString(), isNot(contains(dummyKey)));
      expect(capturedRequest.headers['x-goog-api-key'], dummyKey);

      expect(result, isNotNull);
      expect(result!.dishName, 'スープカレー');
      expect(result.calories, 640.0);
      expect(result.rationale, contains('骨付きチキン'));
    });

    test('APIキーが空の場合はHTTP通信せず null を返す', () async {
      var called = false;
      final mockClient = MockClient((_) async {
        called = true;
        return http.Response('{}', 200);
      });

      final service = GeminiDishEstimationService(client: mockClient);
      final result = await service.estimateDish(
        dishName: 'スープカレー',
        apiKey: '   ',
      );

      expect(result, isNull);
      expect(called, isFalse);
    });

    test('HTTPエラー時はキーを含まない例外を送出する', () async {
      final mockClient = MockClient(
        (_) async => http.Response('{"error":"unauthorized"}', 401),
      );
      final service = GeminiDishEstimationService(client: mockClient);
      const dummyKey = 'dummy-secret-placeholder';

      Object? caught;
      try {
        await service.estimateDish(dishName: 'スープカレー', apiKey: dummyKey);
      } catch (e) {
        caught = e;
      }

      expect(caught, isNotNull);
      expect(caught.toString(), contains('401'));
      expect(caught.toString(), isNot(contains(dummyKey)));
    });
  });

  group('GeminiSettingsStorage（端末内保存）', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('APIキーの保存・読み込み・削除ができる', () async {
      final storage = GeminiSettingsStorage();
      expect(await storage.loadApiKey(), isNull);

      await storage.saveApiKey('  placeholder-key-value  ');
      expect(await storage.loadApiKey(), 'placeholder-key-value');

      await storage.clearApiKey();
      expect(await storage.loadApiKey(), isNull);

      // 空文字保存でも削除扱いになる
      await storage.saveApiKey('placeholder-key-value');
      await storage.saveApiKey('   ');
      expect(await storage.loadApiKey(), isNull);
    });
  });
}

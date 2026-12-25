import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/core/theme.dart';
import 'package:fitmeal_ai/models/custom_food.dart';
import 'package:fitmeal_ai/screens/meal/dish_estimation_screen.dart';
import 'package:fitmeal_ai/services/custom_food_storage.dart';
import 'package:fitmeal_ai/services/dish_estimation_service.dart';
import 'package:fitmeal_ai/services/food_database.dart';
import 'package:fitmeal_ai/services/gemini_dish_estimation_service.dart';
import 'package:fitmeal_ai/services/gemini_settings_storage.dart';

void main() {
  final foodDb = FoodDatabase.parse(
    File('assets/foods.json').readAsStringSync(),
  );
  final templateDb = DishTemplateDatabase.parse(
    File('assets/dish_templates.json').readAsStringSync(),
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> openEstimationScreen(
    WidgetTester tester, {
    required String initialDishName,
    required void Function(CustomFood?) onResult,
    GeminiDishEstimationService? geminiService,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                final result = await Navigator.push<CustomFood>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => DishEstimationScreen(
                      initialDishName: initialDishName,
                      foodDatabase: foodDb,
                      dishTemplateDatabase: templateDb,
                      geminiService: geminiService,
                    ),
                  ),
                );
                onResult(result);
              },
              child: const Text('開く'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();
  }

  testWidgets('APIキー未設定時はローカルテンプレート推定の内訳表示→材料量/数値修正→推定プリセット保存が完結する', (
    WidgetTester tester,
  ) async {
    CustomFood? saved;
    await openEstimationScreen(
      tester,
      initialDishName: 'カルボナーラ',
      onResult: (food) => saved = food,
    );

    // ローカルテンプレート結果と材料内訳が表示される
    expect(find.text('レシピテンプレート（ローカル）'), findsOneWidget);
    expect(find.byKey(const Key('gemini_not_configured_hint')), findsOneWidget);
    expect(find.text('スパゲッティ（ゆで）'), findsOneWidget);

    final initialCalories = double.parse(
      tester
          .widget<TextField>(find.byKey(const Key('estimate_calories_field')))
          .controller!
          .text,
    );

    // 1つ目の材料（スパゲッティ 240g）を 120g に減らすと合計カロリーが自動再計算される
    await tester.enterText(
      find.byKey(const Key('ingredient_grams_field_0')),
      '120',
    );
    await tester.pumpAndSettle();

    final recalculatedCalories = double.parse(
      tester
          .widget<TextField>(find.byKey(const Key('estimate_calories_field')))
          .controller!
          .text,
    );
    expect(recalculatedCalories, lessThan(initialCalories));

    // さらに合計カロリーとカテゴリを手動修正して保存する
    await tester.ensureVisible(
      find.byKey(const Key('estimate_category_homeDish')),
    );
    await tester.tap(find.byKey(const Key('estimate_category_homeDish')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const Key('estimate_calories_field')),
    );
    await tester.enterText(
      find.byKey(const Key('estimate_calories_field')),
      '650',
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const Key('save_estimated_preset_button')),
    );
    await tester.tap(find.byKey(const Key('save_estimated_preset_button')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.name, 'カルボナーラ');
    expect(saved!.category, CustomFoodCategory.homeDish);
    expect(saved!.isEstimated, isTrue);
    expect(saved!.servingLabel, '1人前');

    // 100gあたり換算で保存され、1人前重量で元の 650kcal に戻る
    final scaled = saved!.toFood().scale(saved!.servingGrams!);
    expect(scaled.kcal, closeTo(650.0, 0.5));

    // CustomFoodStorage にも保存されている
    final stored = await CustomFoodStorage().loadCustomFoods();
    expect(stored.length, 1);
    expect(stored.single.isEstimated, isTrue);
    expect(stored.single.category, CustomFoodCategory.homeDish);
  });

  testWidgets('ローカル未一致（型フォールバック）＋APIキー設定済みなら自動でGemini API推定結果と根拠を反映する', (
    WidgetTester tester,
  ) async {
    await GeminiSettingsStorage().saveApiKey('placeholder-test-key');

    final mockClient = MockClient((_) async {
      return http.Response(
        jsonEncode({
          'candidates': [
            {
              'content': {
                'parts': [
                  {
                    'text': jsonEncode({
                      'dishName': '札幌スープカレー',
                      'category': 'eatingOut',
                      'servingLabel': '1人前',
                      'servingGrams': 480,
                      'calories': 680,
                      'protein': 30,
                      'fat': 24,
                      'carbs': 85,
                      'rationale': 'チキンレッグと素揚げ野菜、ターメリックライス200gから算出しました。',
                      'ingredients': [
                        {'name': 'チキンレッグ', 'grams': 150},
                        {'name': '素揚げ野菜', 'grams': 130},
                        {'name': 'ライス', 'grams': 200},
                      ],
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

    CustomFood? saved;
    await openEstimationScreen(
      tester,
      initialDishName: '札幌スープカレー',
      geminiService: GeminiDishEstimationService(client: mockClient),
      onResult: (food) => saved = food,
    );

    expect(find.text('Gemini AI 推定'), findsOneWidget);
    expect(find.textContaining('チキンレッグと素揚げ野菜'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('estimate_calories_field')))
          .controller!
          .text,
      '680',
    );

    await tester.ensureVisible(
      find.byKey(const Key('save_estimated_preset_button')),
    );
    await tester.tap(find.byKey(const Key('save_estimated_preset_button')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.name, '札幌スープカレー');
    expect(saved!.category, CustomFoodCategory.eatingOut);
    expect(saved!.isEstimated, isTrue);
    expect(saved!.estimateNote, contains('Gemini AI'));
  });

  testWidgets('Gemini API 通信失敗時はローカル型フォールバックの結果を保持したまま保存できる', (
    WidgetTester tester,
  ) async {
    await GeminiSettingsStorage().saveApiKey('placeholder-test-key');

    final failingClient = MockClient(
      (_) async => http.Response('{"error":"server error"}', 500),
    );

    CustomFood? saved;
    await openEstimationScreen(
      tester,
      initialDishName: '特製海鮮チゲ鍋',
      geminiService: GeminiDishEstimationService(client: failingClient),
      onResult: (food) => saved = food,
    );

    // 通信失敗バナーが出つつ、ローカルの「鍋料理」型フォールバック結果がそのまま残る
    expect(find.byKey(const Key('estimation_notice_banner')), findsOneWidget);
    expect(find.textContaining('通信に失敗したため'), findsOneWidget);
    expect(find.text('料理の型から概算（ローカル）'), findsOneWidget);
    expect(find.textContaining('鍋料理'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const Key('save_estimated_preset_button')),
    );
    await tester.tap(find.byKey(const Key('save_estimated_preset_button')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.name, '特製海鮮チゲ鍋');
    expect(saved!.isEstimated, isTrue);
    expect(saved!.caloriesPer100g, greaterThan(0));
  });
}

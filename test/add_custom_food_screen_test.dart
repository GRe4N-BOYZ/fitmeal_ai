import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/core/theme.dart';
import 'package:fitmeal_ai/models/custom_food.dart';
import 'package:fitmeal_ai/screens/meal/add_custom_food_screen.dart';
import 'package:fitmeal_ai/services/custom_food_storage.dart';
import 'package:fitmeal_ai/services/nutrition_ocr_parser.dart';
import 'package:fitmeal_ai/services/nutrition_ocr_service.dart';
import 'package:fitmeal_ai/services/open_food_facts_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> openCustomFoodScreen(
    WidgetTester tester, {
    required void Function(CustomFood?) onResult,
    CustomFood? initialFood,
    String? initialBarcode,
    OpenFoodFactsProduct? initialProduct,
    String? initialNotice,
    OpenFoodFactsService? offService,
    Future<ParsedNutrition?> Function(OcrImageSource source)? onScanOcr,
    Future<String?> Function(BuildContext context)? onScanBarcode,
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
                    builder: (_) => AddCustomFoodScreen(
                      initialFood: initialFood,
                      initialBarcode: initialBarcode,
                      initialProduct: initialProduct,
                      initialNotice: initialNotice,
                      openFoodFactsService: offService,
                      onScanOcr: onScanOcr,
                      onScanBarcode: onScanBarcode,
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

  testWidgets('1食分基準で手入力すると100gあたりへ換算して保存される', (
    WidgetTester tester,
  ) async {
    CustomFood? saved;
    await openCustomFoodScreen(tester, onResult: (food) => saved = food);

    await tester.enterText(
      find.byKey(const Key('custom_food_name_field')),
      'マイプロテイン チョコ',
    );
    await tester.tap(find.byKey(const Key('basis_chip_perServing')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('custom_food_serving_field')),
      '25',
    );
    await tester.enterText(
      find.byKey(const Key('custom_food_serving_label_field')),
      '1スクープ',
    );
    await tester.enterText(
      find.byKey(const Key('custom_food_calories_field')),
      '100',
    );
    await tester.enterText(
      find.byKey(const Key('custom_food_protein_field')),
      '20',
    );
    await tester.enterText(
      find.byKey(const Key('custom_food_fat_field')),
      '1.5',
    );
    await tester.enterText(
      find.byKey(const Key('custom_food_carbs_field')),
      '2',
    );
    await tester.pumpAndSettle();

    // 100gあたりへの換算プレビューが表示される
    expect(
      find.byKey(const Key('per100g_conversion_preview')),
      findsOneWidget,
    );
    expect(find.textContaining('400 kcal'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const Key('save_custom_food_button')),
    );
    await tester.tap(find.byKey(const Key('save_custom_food_button')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.name, 'マイプロテイン チョコ');
    expect(saved!.servingGrams, 25.0);
    expect(saved!.servingLabel, '1スクープ');
    expect(saved!.caloriesPer100g, 400.0);
    expect(saved!.proteinPer100g, 80.0);
    expect(saved!.fatPer100g, 6.0);
    expect(saved!.carbsPer100g, 8.0);

    // SharedPreferences にも保存されている
    final stored = await CustomFoodStorage().loadCustomFoods();
    expect(stored.length, 1);
    expect(stored.first.name, 'マイプロテイン チョコ');
  });

  testWidgets('成分表示OCRの読み取り結果がフォームに自動入力され、ユーザーが確認して保存できる', (
    WidgetTester tester,
  ) async {
    CustomFood? saved;
    await openCustomFoodScreen(
      tester,
      onResult: (food) => saved = food,
      onScanOcr: (_) async => parseNutritionLabelText('''
栄養成分表示 1食(30g)当たり
エネルギー 120kcal
たんぱく質 22.5g
脂質 1.8g
炭水化物 3.6g
'''),
    );

    await tester.tap(find.byKey(const Key('scan_ocr_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ocr_source_camera')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('custom_food_notice_banner')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('custom_food_calories_field')))
          .controller!
          .text,
      '120',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('custom_food_serving_field')))
          .controller!
          .text,
      '30',
    );

    await tester.enterText(
      find.byKey(const Key('custom_food_name_field')),
      'OCRプロテイン',
    );
    await tester.ensureVisible(
      find.byKey(const Key('save_custom_food_button')),
    );
    await tester.tap(find.byKey(const Key('save_custom_food_button')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.caloriesPer100g, 400.0);
    expect(saved!.proteinPer100g, 75.0);
  });

  testWidgets('バーコード読取で Open Food Facts ヒット時に自動入力され、バーコード付きで保存できる', (
    WidgetTester tester,
  ) async {
    final mockClient = MockClient((_) async {
      return http.Response(
        jsonEncode({
          'code': '4902720123456',
          'status': 1,
          'product': {
            'product_name_ja': 'オイコス プレーン無糖',
            'serving_quantity': 113,
            'nutriments': {
              'energy-kcal_100g': 64,
              'proteins_100g': 10.6,
              'fat_100g': 0,
              'carbohydrates_100g': 4.6,
            },
          },
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    CustomFood? saved;
    await openCustomFoodScreen(
      tester,
      onResult: (food) => saved = food,
      offService: OpenFoodFactsService(client: mockClient),
      onScanBarcode: (_) async => '4902720123456',
    );

    await tester.tap(find.byKey(const Key('scan_barcode_in_form_button')));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextField>(find.byKey(const Key('custom_food_name_field')))
          .controller!
          .text,
      'オイコス プレーン無糖',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('custom_food_barcode_field')))
          .controller!
          .text,
      '4902720123456',
    );

    await tester.ensureVisible(
      find.byKey(const Key('save_custom_food_button')),
    );
    await tester.tap(find.byKey(const Key('save_custom_food_button')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.barcode, '4902720123456');
    expect(saved!.servingGrams, 113.0);
    expect(saved!.proteinPer100g, 10.6);
  });

  testWidgets('バーコード読取で Open Food Facts 未登録時は案内を出しつつバーコードを保持する', (
    WidgetTester tester,
  ) async {
    final mockClient = MockClient((_) async {
      return http.Response(jsonEncode({'status': 0}), 200);
    });

    await openCustomFoodScreen(
      tester,
      onResult: (_) {},
      offService: OpenFoodFactsService(client: mockClient),
      onScanBarcode: (_) async => '4900000999999',
    );

    await tester.tap(find.byKey(const Key('scan_barcode_in_form_button')));
    await tester.pumpAndSettle();

    expect(find.textContaining('見つかりませんでした'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('custom_food_barcode_field')))
          .controller!
          .text,
      '4900000999999',
    );
  });

  testWidgets('initialFood 指定時は編集モードで初期値が入り、同じ ID で上書き保存できる', (
    WidgetTester tester,
  ) async {
    const existing = CustomFood(
      id: 'custom_edit_1',
      name: 'ザバス ココア',
      caloriesPer100g: 396.5,
      proteinPer100g: 71.43,
      fatPer100g: 5.4,
      carbsPer100g: 13.9,
      barcode: '4902777302102',
      servingGrams: 28,
      servingLabel: '1食分',
    );
    await CustomFoodStorage().upsertCustomFood(existing);

    CustomFood? updated;
    await openCustomFoodScreen(
      tester,
      initialFood: existing,
      onResult: (food) => updated = food,
    );

    expect(find.text('カスタム食品を編集'), findsOneWidget);
    expect(find.text('変更を保存'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('custom_food_name_field')))
          .controller!
          .text,
      'ザバス ココア',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('custom_food_protein_field')))
          .controller!
          .text,
      '71.43',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('custom_food_barcode_field')))
          .controller!
          .text,
      '4902777302102',
    );

    // 食品名とカロリーを変更し、バーコードも空にして保存する
    await tester.enterText(
      find.byKey(const Key('custom_food_name_field')),
      'ザバス リッチショコラ',
    );
    await tester.enterText(
      find.byKey(const Key('custom_food_calories_field')),
      '390',
    );
    await tester.enterText(
      find.byKey(const Key('custom_food_barcode_field')),
      '',
    );
    await tester.ensureVisible(
      find.byKey(const Key('save_custom_food_button')),
    );
    await tester.tap(find.byKey(const Key('save_custom_food_button')));
    await tester.pumpAndSettle();

    expect(updated, isNotNull);
    expect(updated!.id, 'custom_edit_1');
    expect(updated!.name, 'ザバス リッチショコラ');
    expect(updated!.caloriesPer100g, 390.0);
    expect(updated!.proteinPer100g, 71.43);
    expect(updated!.barcode, isNull);

    // ストレージ上も1件のままで上書きされ、旧バーコードでは検索されない
    final stored = await CustomFoodStorage().loadCustomFoods();
    expect(stored.length, 1);
    expect(stored.single.id, 'custom_edit_1');
    expect(stored.single.name, 'ザバス リッチショコラ');
    expect(
      await CustomFoodStorage().findByBarcode('4902777302102'),
      isNull,
    );
  });

  testWidgets(
    '回帰: バーコード4571401995074相当の取得後に「1食分あたり」へ切り替えても二重換算されず正しい100g値で保存される',
    (WidgetTester tester) async {
      final mockClient = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'code': '4571401995074',
            'status': 1,
            'product': {
              'product_name_ja': '100%ナチュラルミセルミックスプロテイン MXPミルクチョコレート味',
              'serving_quantity': 40,
              'serving_size': '40 g',
              'nutrition_data_per': '100g',
              'nutriments': {
                'energy-kcal_100g': 352.5,
                'energy-kcal_serving': 141,
                'proteins_100g': 56,
                'proteins_serving': 22.4,
                'fat_100g': 2,
                'fat_serving': 0.8,
                'carbohydrates_100g': 30.25,
                'carbohydrates_serving': 12.1,
              },
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      CustomFood? saved;
      await openCustomFoodScreen(
        tester,
        onResult: (food) => saved = food,
        offService: OpenFoodFactsService(client: mockClient),
        onScanBarcode: (_) async => '4571401995074',
      );

      // 先に「1食分あたり」を選んでからスキャンしても、OFF取得時は「100gあたり」に戻る
      await tester.tap(find.byKey(const Key('basis_chip_perServing')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('scan_barcode_in_form_button')));
      await tester.pumpAndSettle();

      // 100gあたりの正しい値が入力され、警告は出ない
      expect(
        tester
            .widget<TextField>(
              find.byKey(const Key('custom_food_calories_field')),
            )
            .controller!
            .text,
        '352.5',
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const Key('custom_food_protein_field')),
            )
            .controller!
            .text,
        '56',
      );
      expect(find.byKey(const Key('nutrition_plausibility_warning')), findsNothing);

      // その後ユーザーが「1食分あたり」へ切り替えても、1食分（40g）の値に自動換算される
      await tester.ensureVisible(
        find.byKey(const Key('basis_chip_perServing')),
      );
      await tester.tap(find.byKey(const Key('basis_chip_perServing')));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<TextField>(
              find.byKey(const Key('custom_food_calories_field')),
            )
            .controller!
            .text,
        '141',
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const Key('custom_food_protein_field')),
            )
            .controller!
            .text,
        '22.4',
      );
      expect(find.byKey(const Key('nutrition_plausibility_warning')), findsNothing);

      // そのまま保存しても 2.5倍（881.25 / 140 / 5 / 75.63）にならず正しい 100g 値で保存される
      await tester.ensureVisible(
        find.byKey(const Key('save_custom_food_button')),
      );
      await tester.tap(find.byKey(const Key('save_custom_food_button')));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.barcode, '4571401995074');
      expect(saved!.servingGrams, 40.0);
      expect(saved!.caloriesPer100g, 352.5);
      expect(saved!.proteinPer100g, 56.0);
      expect(saved!.fatPer100g, 2.0);
      expect(saved!.carbsPer100g, 30.25);
    },
  );

  testWidgets('100gあたりP+F+Cが100gを超える場合は警告を表示しつつ、ユーザー判断で保存は許可する', (
    WidgetTester tester,
  ) async {
    CustomFood? saved;
    await openCustomFoodScreen(tester, onResult: (food) => saved = food);

    await tester.enterText(
      find.byKey(const Key('custom_food_name_field')),
      '二重換算テスト食品',
    );
    await tester.enterText(
      find.byKey(const Key('custom_food_calories_field')),
      '881.25',
    );
    await tester.enterText(
      find.byKey(const Key('custom_food_protein_field')),
      '140',
    );
    await tester.enterText(
      find.byKey(const Key('custom_food_fat_field')),
      '5',
    );
    await tester.enterText(
      find.byKey(const Key('custom_food_carbs_field')),
      '75.75',
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('nutrition_plausibility_warning')),
      findsOneWidget,
    );
    expect(find.textContaining('100g超'), findsOneWidget);

    // 警告が出ていても保存は許可される
    await tester.ensureVisible(
      find.byKey(const Key('save_custom_food_button')),
    );
    await tester.tap(find.byKey(const Key('save_custom_food_button')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.proteinPer100g, 140.0);
  });

  testWidgets('100gあたりカロリーが900kcalを超える場合（1食分換算後を含む）は警告を表示し保存も許可する', (
    WidgetTester tester,
  ) async {
    CustomFood? saved;
    await openCustomFoodScreen(tester, onResult: (food) => saved = food);

    await tester.enterText(
      find.byKey(const Key('custom_food_name_field')),
      '高カロリーテスト食品',
    );
    await tester.tap(find.byKey(const Key('basis_chip_perServing')));
    await tester.pumpAndSettle();

    // 1食10gあたり 95kcal → 100gあたり 950kcal（900kcal超）
    await tester.enterText(
      find.byKey(const Key('custom_food_serving_field')),
      '10',
    );
    await tester.enterText(
      find.byKey(const Key('custom_food_calories_field')),
      '95',
    );
    await tester.enterText(
      find.byKey(const Key('custom_food_fat_field')),
      '10',
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('nutrition_plausibility_warning')),
      findsOneWidget,
    );
    expect(find.textContaining('900kcal超'), findsOneWidget);

    // ユーザー判断で保存は許可される
    await tester.ensureVisible(
      find.byKey(const Key('save_custom_food_button')),
    );
    await tester.tap(find.byKey(const Key('save_custom_food_button')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.caloriesPer100g, 950.0);
  });
}

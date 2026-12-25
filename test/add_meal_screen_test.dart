import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/models/custom_food.dart';
import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/screens/meal/add_meal_screen.dart';
import 'package:fitmeal_ai/services/food_database.dart';
import 'package:fitmeal_ai/services/open_food_facts_service.dart';
import 'package:fitmeal_ai/services/unit_preset_database.dart';

void main() {
  final foodDb = FoodDatabase.parse(
    File('assets/foods.json').readAsStringSync(),
  );
  final unitDb = UnitPresetDatabase.parse(
    File('assets/units.json').readAsStringSync(),
  );

  /// AddMealScreen を開いて、保存時に返ってきた Meal を受け取るテスト用ホスト
  Future<Meal?> Function() buildHost(
    WidgetTester tester,
    void Function(Meal?) onResult,
  ) {
    return () async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  final result = await Navigator.push<Meal>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AddMealScreen(
                        foodDatabase: foodDb,
                        unitPresetDatabase: unitDb,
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
      return null;
    };
  }

  testWidgets('定番食品→単位→量感のタップだけでグラム換算されて保存できる', (
    WidgetTester tester,
  ) async {
    Meal? savedMeal;
    await buildHost(tester, (meal) => savedMeal = meal)();

    // 1タップ目: 定番食品「ごはん」を選択（自動で 1杯 150g × ふつう が入る）
    await tester.tap(find.widgetWithText(ActionChip, 'ごはん'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ChoiceChip, '1杯 (150g)'), findsOneWidget);
    expect(find.text('150'), findsOneWidget);

    // 2タップ目: 量感「多め」（×1.3）を選択 → 195g になる
    await tester.tap(find.widgetWithText(ChoiceChip, '多め'));
    await tester.pumpAndSettle();

    expect(find.text('195'), findsOneWidget);
    expect(find.textContaining('この量（195 g）の目安'), findsOneWidget);

    // 保存ボタンを押して戻ってきた Meal を検証
    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(savedMeal, isNotNull);
    expect(savedMeal!.foodId, '01088');
    expect(savedMeal!.foodName, 'ごはん');
    expect(savedMeal!.quantity, 195);
    // 100gあたりの栄養素がそのまま保持され、表示時に換算されること
    final rice = foodDb.byId('01088')!;
    expect(savedMeal!.caloriesPer100g, rice.kcal);
    expect(savedMeal!.calories, closeTo(rice.kcal! * 195 / 100, 0.01));
  });

  testWidgets('検索で選んだ食品は食品群デフォルト単位と量感で切り替えられる', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AddMealScreen(
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 穀類（専用プリセットなし）の「オートミール」を検索して選択
    await tester.enterText(find.byType(TextField).first, 'オートミール');
    await tester.pumpAndSettle();

    await tester.tap(find.text('えんばく オートミール'));
    await tester.pumpAndSettle();

    // 穀類デフォルトの1つ目「1杯 (150g)」が初期選択される
    expect(find.text('150'), findsOneWidget);

    // 単位を「1人前 (200g)」に切り替え
    await tester.tap(find.widgetWithText(ChoiceChip, '1人前 (200g)'));
    await tester.pumpAndSettle();
    expect(find.text('200'), findsOneWidget);

    // 量感を「少なめ」（×0.7）に切り替え → 140g
    await tester.tap(find.widgetWithText(ChoiceChip, '少なめ'));
    await tester.pumpAndSettle();
    expect(find.text('140'), findsOneWidget);
  });

  testWidgets('グラムを直接入力すると単位・量感の選択が解除され手入力値で保存できる', (
    WidgetTester tester,
  ) async {
    Meal? savedMeal;
    await buildHost(tester, (meal) => savedMeal = meal)();

    await tester.tap(find.widgetWithText(ActionChip, '卵'));
    await tester.pumpAndSettle();
    expect(find.text('50'), findsOneWidget);

    // グラム欄を直接 120 に書き換える
    await tester.enterText(find.byType(TextField).at(1), '120');
    await tester.pumpAndSettle();

    final unitChip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, '1個 (50g)'),
    );
    expect(unitChip.selected, isFalse);

    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(savedMeal, isNotNull);
    expect(savedMeal!.foodId, '12004');
    expect(savedMeal!.quantity, 120);
  });

  testWidgets('スロットから渡された区分が初期選択され、画面上部で区分を切り替えられる', (
    WidgetTester tester,
  ) async {
    Meal? savedMeal;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                savedMeal = await Navigator.push<Meal>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AddMealScreen(
                      foodDatabase: foodDb,
                      unitPresetDatabase: unitDb,
                      initialMealType: MealType.dinner,
                      recentMeals: const [],
                    ),
                  ),
                );
              },
              child: const Text('開く'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();

    // 初期表示はスロットから渡された「夕食」
    expect(find.text('🌙 夕食を追加'), findsOneWidget);

    // 画面上部のチップで「間食」へ切り替え
    await tester.tap(find.widgetWithText(ChoiceChip, '🍪 間食'));
    await tester.pumpAndSettle();
    expect(find.text('🍪 間食を追加'), findsOneWidget);

    await tester.tap(find.widgetWithText(ActionChip, '卵'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(savedMeal, isNotNull);
    expect(savedMeal!.mealType, MealType.snack);
    expect(savedMeal!.type, '間食');
  });

  testWidgets('区分未指定のときは現在時刻から自動判定される', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AddMealScreen(
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          initialDateTime: DateTime(2026, 4, 15, 12, 30),
          recentMeals: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('🍱 昼食を追加'), findsOneWidget);
  });

  testWidgets('最近の記録から重複除去した最大8件が表示され、タップで食品選択状態になる', (
    WidgetTester tester,
  ) async {
    final base = DateTime(2026, 4, 15, 8, 0);
    final history = [
      Meal(
        mealType: MealType.breakfast,
        foodName: 'ごはん',
        quantity: 300,
        foodId: '01088',
        date: base,
        caloriesPer100g: 156,
        proteinPer100g: 2.5,
        fatPer100g: 0.3,
        carbsPer100g: 37.1,
      ),
      Meal(
        mealType: MealType.lunch,
        foodName: '鶏むね肉',
        quantity: 220,
        foodId: '11220',
        date: base.add(const Duration(hours: 4)),
        caloriesPer100g: 105,
        proteinPer100g: 23.3,
        fatPer100g: 1.9,
        carbsPer100g: 0.1,
      ),
      // 同一食品名（ごはん）の最新記録
      Meal(
        mealType: MealType.dinner,
        foodName: 'ごはん',
        quantity: 280,
        foodId: '01088',
        date: base.add(const Duration(hours: 10)),
        caloriesPer100g: 156,
        proteinPer100g: 2.5,
        fatPer100g: 0.3,
        carbsPer100g: 37.1,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: AddMealScreen(
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          initialMealType: MealType.lunch,
          recentMeals: history,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final recentSection = find.byKey(const Key('recent_meals_section'));
    expect(recentSection, findsOneWidget);
    expect(find.text('最近の記録'), findsOneWidget);

    // 重複除去されて「ごはん」と「鶏むね肉」の2件のみ表示される
    final recentChips = find.descendant(
      of: recentSection,
      matching: find.byType(ActionChip),
    );
    expect(recentChips, findsNWidgets(2));

    // 「ごはん」をタップすると選択状態になり、過去の280gではなく初期単位（1杯 150g）で量を改めて選べる
    await tester.tap(
      find.descendant(
        of: recentSection,
        matching: find.widgetWithText(ActionChip, 'ごはん'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ChoiceChip, '1杯 (150g)'), findsOneWidget);
    expect(find.text('150'), findsOneWidget);
    expect(find.text('280'), findsNothing);
  });

  testWidgets('検索結果にカスタム食品と成分表が区別して混在表示され、1食分の単位プリセットで保存できる', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    Meal? savedMeal;
    const customChicken = CustomFood(
      id: 'custom_chicken',
      name: '自家製 鶏むね肉ハム',
      caloriesPer100g: 112,
      proteinPer100g: 24.0,
      fatPer100g: 1.5,
      carbsPer100g: 0.4,
      servingGrams: 80,
      servingLabel: '1パック',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                savedMeal = await Navigator.push<Meal>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AddMealScreen(
                      foodDatabase: foodDb,
                      unitPresetDatabase: unitDb,
                      recentMeals: const [],
                      customFoods: const [customChicken],
                    ),
                  ),
                );
              },
              child: const Text('開く'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();

    // 「鶏むね肉」で検索するとカスタム食品と成分表の両方が候補に出る
    await tester.enterText(find.byType(TextField).first, '鶏むね肉');
    await tester.pumpAndSettle();

    final candidatesCard = find.byKey(const Key('food_search_candidates'));
    expect(candidatesCard, findsOneWidget);
    expect(
      find.descendant(of: candidatesCard, matching: find.text('カスタム')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: candidatesCard, matching: find.text('成分表')),
      findsWidgets,
    );

    // カスタム食品を選ぶと 1パック (80g) の単位プリセットが適用される
    await tester.tap(
      find.descendant(of: candidatesCard, matching: find.text('自家製 鶏むね肉ハム')),
    );
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ChoiceChip, '1パック (80g)'), findsOneWidget);
    expect(find.text('80'), findsOneWidget);

    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(savedMeal, isNotNull);
    expect(savedMeal!.foodId, 'custom_chicken');
    expect(savedMeal!.quantity, 80);
    expect(savedMeal!.caloriesPer100g, 112);
    expect(savedMeal!.protein, closeTo(24.0 * 80 / 100, 0.01));
  });

  testWidgets('よく使う食品に定番商品プリセット（ホエイプロテイン等）が表示され選択・保存できる', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    Meal? savedMeal;
    await buildHost(tester, (meal) => savedMeal = meal)();

    expect(find.widgetWithText(ActionChip, 'ホエイプロテイン'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'サラダチキン'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'ギリシャヨーグルト（無糖）'), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(ActionChip, 'ホエイプロテイン'));
    await tester.tap(find.widgetWithText(ActionChip, 'ホエイプロテイン'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ChoiceChip, '1杯 (30g)'), findsOneWidget);
    expect(find.text('30'), findsOneWidget);

    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(savedMeal, isNotNull);
    expect(savedMeal!.foodName, 'ホエイプロテイン');
    expect(savedMeal!.quantity, 30);
    expect(savedMeal!.calories, closeTo(120, 0.1));
  });

  testWidgets('バーコード読取で登録済みカスタム食品に一致したら即選択される', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    const registered = CustomFood(
      id: 'custom_barcode_1',
      name: 'ザバス ホエイ100 ココア',
      caloriesPer100g: 396,
      proteinPer100g: 70.0,
      fatPer100g: 5.4,
      carbsPer100g: 16.8,
      barcode: '4902777302102',
      servingGrams: 28,
      servingLabel: '1食分',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: AddMealScreen(
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          recentMeals: const [],
          customFoods: const [registered],
          onScanBarcode: (_) async => '4902777302102',
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('scan_barcode_button')));
    await tester.pumpAndSettle();

    expect(find.text('ザバス ホエイ100 ココア'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '1食分 (28g)'), findsOneWidget);
    expect(find.text('28'), findsOneWidget);
  });

  testWidgets('バーコード読取で未登録時は Open Food Facts 照合後に登録画面へ遷移し、登録後そのまま選択される', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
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

    await tester.pumpWidget(
      MaterialApp(
        home: AddMealScreen(
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          recentMeals: const [],
          customFoods: const [],
          openFoodFactsService: OpenFoodFactsService(client: mockClient),
          onScanBarcode: (_) async => '4902720123456',
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('scan_barcode_button')));
    await tester.pumpAndSettle();

    // 自動入力されたカスタム食品登録画面が開く
    expect(find.text('カスタム食品を登録'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('custom_food_name_field')))
          .controller!
          .text,
      'オイコス プレーン無糖',
    );

    // そのまま登録すると AddMealScreen に戻って選択状態になる
    await tester.ensureVisible(
      find.byKey(const Key('save_custom_food_button')),
    );
    await tester.tap(find.byKey(const Key('save_custom_food_button')));
    await tester.pumpAndSettle();

    expect(find.text('オイコス プレーン無糖'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '1食分 (113g)'), findsOneWidget);
    expect(find.text('113'), findsOneWidget);
  });
}

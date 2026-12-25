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
import 'package:fitmeal_ai/services/chain_preset_database.dart';
import 'package:fitmeal_ai/services/custom_food_storage.dart';
import 'package:fitmeal_ai/services/dish_estimation_service.dart';
import 'package:fitmeal_ai/services/food_database.dart';
import 'package:fitmeal_ai/services/home_dish_preset_database.dart';
import 'package:fitmeal_ai/services/meal_storage.dart';
import 'package:fitmeal_ai/services/open_food_facts_service.dart';
import 'package:fitmeal_ai/services/unit_preset_database.dart';

void main() {
  final foodDb = FoodDatabase.parse(
    File('assets/foods.json').readAsStringSync(),
  );
  final unitDb = UnitPresetDatabase.parse(
    File('assets/units.json').readAsStringSync(),
  );
  final chainDb = ChainPresetDatabase.parse(
    File('assets/chain_presets.json').readAsStringSync(),
  );
  final homeDishDb = HomeDishPresetDatabase.parse(
    File('assets/home_dish_presets.json').readAsStringSync(),
  );
  final dishTemplateDb = DishTemplateDatabase.parse(
    File('assets/dish_templates.json').readAsStringSync(),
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

  testWidgets('食事追加画面からカスタム食品一覧へ遷移し、編集した内容が食事追加画面に反映される', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final storage = CustomFoodStorage();
    await storage.saveCustomFoods(const [
      CustomFood(
        id: 'custom_sync_1',
        name: 'プロテイン 旧名称',
        caloriesPer100g: 400,
        proteinPer100g: 70,
        fatPer100g: 6,
        carbsPer100g: 15,
        servingGrams: 30,
        servingLabel: '1杯',
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: AddMealScreen(
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          recentMeals: const [],
          customFoodStorage: storage,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.widgetWithText(ActionChip, 'プロテイン 旧名称'),
      findsOneWidget,
    );

    // 「編集・削除」導線からカスタム食品管理画面へ遷移
    await tester.tap(find.byKey(const Key('manage_custom_foods_inline_button')));
    await tester.pumpAndSettle();

    expect(find.text('カスタム食品の管理'), findsOneWidget);
    await tester.tap(find.byKey(const Key('edit_custom_food_custom_sync_1')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('custom_food_name_field')),
      'プロテイン 新名称',
    );
    await tester.ensureVisible(
      find.byKey(const Key('save_custom_food_button')),
    );
    await tester.tap(find.byKey(const Key('save_custom_food_button')));
    await tester.pumpAndSettle();

    // 食事追加画面へ戻ると新名称のチップに更新されている
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ActionChip, 'プロテイン 新名称'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'プロテイン 旧名称'), findsNothing);
  });

  testWidgets('バーコード紐付け済みカスタム食品を削除すると次回スキャンで再登録フローに戻る', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final storage = CustomFoodStorage();
    await storage.saveCustomFoods(const [
      CustomFood(
        id: 'custom_barcode_del',
        name: 'ザバス ココア',
        caloriesPer100g: 396,
        proteinPer100g: 70.0,
        fatPer100g: 5.4,
        carbsPer100g: 16.8,
        barcode: '4902777302102',
        servingGrams: 28,
        servingLabel: '1食分',
      ),
    ]);

    final mockClient = MockClient((_) async {
      return http.Response(jsonEncode({'status': 0}), 200);
    });

    await tester.pumpWidget(
      MaterialApp(
        home: AddMealScreen(
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          recentMeals: const [],
          customFoodStorage: storage,
          openFoodFactsService: OpenFoodFactsService(client: mockClient),
          onScanBarcode: (_) async => '4902777302102',
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 削除前: バーコードスキャンで登録済みカスタム食品が即選択される
    await tester.tap(find.byKey(const Key('scan_barcode_button')));
    await tester.pumpAndSettle();
    expect(find.text('ザバス ココア'), findsOneWidget);

    // AppBar の管理導線からカスタム食品一覧を開いて削除する
    await tester.tap(find.byKey(const Key('open_custom_food_list_button')));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('delete_custom_food_custom_barcode_del')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('confirm_delete_custom_food_button')),
    );
    await tester.pumpAndSettle();

    // 食事追加画面へ戻ると削除された食品の選択状態もクリアされている
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('ザバス ココア'), findsNothing);

    // 削除後: 同じバーコードをスキャンすると再登録フロー（登録画面）へ進む
    await tester.tap(find.byKey(const Key('scan_barcode_button')));
    await tester.pumpAndSettle();

    expect(find.text('カスタム食品を登録'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('custom_food_barcode_field')))
          .controller!
          .text,
      '4902777302102',
    );
  });

  testWidgets('食事記録に使われたカスタム食品を削除しても最近の記録・過去記録の栄養値は壊れない', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final customStorage = CustomFoodStorage();
    final mealStorage = MealStorage();

    const customFood = CustomFood(
      id: 'custom_history_1',
      name: 'マイプロテイン ミルクティー',
      caloriesPer100g: 400,
      proteinPer100g: 75,
      fatPer100g: 6,
      carbsPer100g: 12,
      servingGrams: 30,
      servingLabel: '1杯',
    );
    await customStorage.saveCustomFoods(const [customFood]);

    final pastMeal = Meal(
      mealType: MealType.snack,
      foodName: customFood.name,
      quantity: 30,
      foodId: customFood.id,
      date: DateTime(2026, 5, 2, 15, 0),
      caloriesPer100g: customFood.caloriesPer100g,
      proteinPer100g: customFood.proteinPer100g,
      fatPer100g: customFood.fatPer100g,
      carbsPer100g: customFood.carbsPer100g,
    );
    await mealStorage.saveMeals([pastMeal]);

    await tester.pumpWidget(
      MaterialApp(
        home: AddMealScreen(
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          recentMeals: [pastMeal],
          customFoodStorage: customStorage,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 管理画面からカスタム食品を削除
    await tester.tap(find.byKey(const Key('open_custom_food_list_button')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('delete_custom_food_custom_history_1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('confirm_delete_custom_food_button')),
    );
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();

    // 最近の記録チップから選んでも過去記録に保持された栄養素がそのまま使える
    final recentSection = find.byKey(const Key('recent_meals_section'));
    await tester.tap(
      find.descendant(
        of: recentSection,
        matching: find.widgetWithText(ActionChip, 'マイプロテイン ミルクティー'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('100gあたり: 400 kcal'), findsOneWidget);

    // MealStorage に保存された過去記録も壊れていない
    final savedMeals = await mealStorage.loadMeals();
    expect(savedMeals.length, 1);
    expect(savedMeals.single.calories, closeTo(120, 0.01));
    expect(savedMeals.single.protein, closeTo(22.5, 0.01));
  });

  testWidgets('チェーン名で外食プリセットを検索し、重量あり品目（ケンタッキー）を1食分＋量感で登録できる', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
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
                      chainPresetDatabase: chainDb,
                      recentMeals: const [],
                      customFoods: const [],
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

    // 「ケンタッキー」で検索してオリジナルチキン1ピースを選ぶ
    await tester.enterText(find.byType(TextField).first, 'ケンタッキー');
    await tester.pumpAndSettle();

    final candidatesCard = find.byKey(const Key('food_search_candidates'));
    expect(candidatesCard, findsOneWidget);
    expect(
      find.descendant(of: candidatesCard, matching: find.text('外食')),
      findsWidgets,
    );
    expect(
      find.descendant(
        of: candidatesCard,
        matching: find.text('ケンタッキーフライドチキン オリジナルチキン1ピース'),
      ),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(
        of: candidatesCard,
        matching: find.text('ケンタッキーフライドチキン オリジナルチキン1ピース'),
      ),
    );
    await tester.pumpAndSettle();

    // 1食分 (87g) が初期選択される
    expect(find.widgetWithText(ChoiceChip, '1食分 (87g)'), findsOneWidget);
    expect(find.text('87'), findsOneWidget);
    expect(find.textContaining('この量（87 g）の目安'), findsOneWidget);

    // 推定値ではないので推定バッジは出ない
    expect(
      find.byKey(const Key('selected_chain_estimated_badge')),
      findsNothing,
    );

    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(savedMeal, isNotNull);
    expect(savedMeal!.foodName, 'ケンタッキーフライドチキン オリジナルチキン1ピース');
    expect(savedMeal!.quantity, 87);
    expect(savedMeal!.calories, closeTo(218, 0.1));
    expect(savedMeal!.protein, closeTo(16.5, 0.1));
  });

  testWidgets('略称（マック・サイゼ）検索でヒットし、推定品目には推定表示が付き、1食分基準の量感で保存できる', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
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
                      chainPresetDatabase: chainDb,
                      recentMeals: const [],
                      customFoods: const [],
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

    // 「マック」検索でマクドナルドの品目がヒットする
    await tester.enterText(find.byType(TextField).first, 'マック');
    await tester.pumpAndSettle();
    expect(find.text('マクドナルド ビッグマック'), findsOneWidget);
    expect(find.text('マクドナルド ハンバーガー'), findsOneWidget);

    // 「サイゼ」検索でサイゼリヤの推定品目がヒットし、「推定」バッジが表示される
    await tester.enterText(find.byType(TextField).first, 'サイゼ');
    await tester.pumpAndSettle();

    final candidatesCard = find.byKey(const Key('food_search_candidates'));
    expect(
      find.descendant(of: candidatesCard, matching: find.text('サイゼリヤ ミラノ風ドリア')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: candidatesCard, matching: find.text('推定')),
      findsWidgets,
    );

    await tester.tap(
      find.descendant(of: candidatesCard, matching: find.text('サイゼリヤ ミラノ風ドリア')),
    );
    await tester.pumpAndSettle();

    // 選択後も「推定」バッジと注記が表示される
    expect(
      find.byKey(const Key('selected_chain_estimated_badge')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('selected_chain_estimate_note')),
      findsOneWidget,
    );
    expect(find.widgetWithText(ChoiceChip, '1食分'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.textContaining('この量（1 食分）の目安'), findsOneWidget);

    // 量感「多め」（×1.3）に切り替えて保存
    await tester.tap(find.widgetWithText(ChoiceChip, '多め'));
    await tester.pumpAndSettle();
    expect(find.text('1.3'), findsOneWidget);
    expect(find.textContaining('この量（1.3 食分）の目安'), findsOneWidget);

    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(savedMeal, isNotNull);
    expect(savedMeal!.foodName, 'サイゼリヤ ミラノ風ドリア');
    expect(savedMeal!.quantity, closeTo(130, 0.01));
    expect(savedMeal!.calories, closeTo(558 * 1.3, 0.1));
    expect(savedMeal!.protein, closeTo(18.0 * 1.3, 0.1));
  });

  testWidgets('よく使う食品に外食チェーンプリセットが表示され、チェーン絞り込みから選択できる', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      MaterialApp(
        home: AddMealScreen(
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          chainPresetDatabase: chainDb,
          recentMeals: const [],
          customFoods: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 初期表示では代表メニュー（推定表示付き含む）が並ぶ
    final chainSection = find.byKey(const Key('chain_presets_section'));
    expect(chainSection, findsOneWidget);
    expect(
      find.descendant(
        of: chainSection,
        matching: find.widgetWithText(ActionChip, 'マクドナルド ビッグマック'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: chainSection,
        matching: find.widgetWithText(ActionChip, 'サイゼリヤ ミラノ風ドリア（推定）'),
      ),
      findsOneWidget,
    );

    // 「吉野家」チップで絞り込むと吉野家のメニュー一覧が出る
    final yoshinoyaChip = find.byKey(const Key('chain_filter_吉野家'));
    await tester.ensureVisible(yoshinoyaChip);
    await tester.tap(yoshinoyaChip);
    await tester.pumpAndSettle();

    final gyudonChip = find.descendant(
      of: chainSection,
      matching: find.widgetWithText(ActionChip, '牛丼並盛'),
    );
    expect(gyudonChip, findsOneWidget);

    await tester.ensureVisible(gyudonChip);
    await tester.tap(gyudonChip);
    await tester.pumpAndSettle();

    expect(find.text('吉野家 牛丼並盛'), findsOneWidget);
    expect(find.textContaining('633 kcal'), findsWidgets);
  });

  testWidgets('家庭料理プリセットを料理名で検索し、推定表示＋1人前単位＋量感で登録できる', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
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
                      chainPresetDatabase: chainDb,
                      homeDishPresetDatabase: homeDishDb,
                      recentMeals: const [],
                      customFoods: const [],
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

    // 「カレー」「味噌汁」「キムチ鍋」で検索ヒットすることを確認
    await tester.enterText(find.byType(TextField).first, 'カレー');
    await tester.pumpAndSettle();
    final candidatesCard = find.byKey(const Key('food_search_candidates'));
    expect(
      find.descendant(of: candidatesCard, matching: find.text('カレーライス')),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField).first, '味噌汁');
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: candidatesCard, matching: find.text('味噌汁')),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField).first, 'キムチ鍋');
    await tester.pumpAndSettle();

    expect(candidatesCard, findsOneWidget);
    expect(
      find.descendant(of: candidatesCard, matching: find.text('キムチ鍋（1人前）')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: candidatesCard, matching: find.text('家庭料理')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: candidatesCard, matching: find.text('推定')),
      findsWidgets,
    );

    // 選択すると 1人前 (450g) と推定バッジ・注記が表示される
    await tester.tap(
      find.descendant(of: candidatesCard, matching: find.text('キムチ鍋（1人前）')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('selected_home_dish_estimated_badge')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('selected_home_dish_estimate_note')),
      findsOneWidget,
    );
    expect(find.widgetWithText(ChoiceChip, '1人前 (450g)'), findsOneWidget);
    expect(find.text('450'), findsOneWidget);

    // 量感「少なめ」（×0.7）に切り替えると 315g になり、その量で保存できる
    await tester.tap(find.widgetWithText(ChoiceChip, '少なめ'));
    await tester.pumpAndSettle();
    expect(find.text('315'), findsOneWidget);
    expect(find.textContaining('この量（315 g）の目安'), findsOneWidget);

    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(savedMeal, isNotNull);
    expect(savedMeal!.foodId, 'home_dish:キムチ鍋（1人前）');
    expect(savedMeal!.foodName, 'キムチ鍋（1人前）');
    expect(savedMeal!.quantity, 315);
    expect(savedMeal!.calories, closeTo(450 * 0.7, 0.2));
    expect(savedMeal!.protein, closeTo(25 * 0.7, 0.2));
  });

  testWidgets('よく使う食品に家庭料理セクションが推定表示付きで表示され、全件展開と選択ができる', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      MaterialApp(
        home: AddMealScreen(
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          chainPresetDatabase: chainDb,
          homeDishPresetDatabase: homeDishDb,
          recentMeals: const [],
          customFoods: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    final homeDishSection = find.byKey(const Key('home_dish_presets_section'));
    expect(homeDishSection, findsOneWidget);
    expect(
      find.byKey(const Key('home_dish_section_estimated_badge')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: homeDishSection,
        matching: find.widgetWithText(ActionChip, 'キムチ鍋（1人前）'),
      ),
      findsOneWidget,
    );

    // 「すべて表示（35品）」で35品目のクリームシチューも表示して選択できる
    final toggleButton = find.byKey(const Key('toggle_all_home_dishes_button'));
    await tester.ensureVisible(toggleButton);
    await tester.tap(toggleButton);
    await tester.pumpAndSettle();

    final stewChip = find.descendant(
      of: homeDishSection,
      matching: find.widgetWithText(ActionChip, 'クリームシチュー'),
    );
    expect(stewChip, findsOneWidget);
    await tester.ensureVisible(stewChip);
    await tester.tap(stewChip);
    await tester.pumpAndSettle();

    expect(find.text('クリームシチュー'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, '1人前 (300g)'), findsOneWidget);
    expect(find.text('300'), findsOneWidget);
  });

  testWidgets('よく使う食品と家庭料理セクションが、使用回数→最近使った順で並び、未記録は従来順で後ろに残る', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    Meal makeHistory(String name, String id, DateTime date) => Meal(
      mealType: MealType.lunch,
      foodName: name,
      quantity: 100,
      foodId: id,
      date: date,
      caloriesPer100g: 100,
      proteinPer100g: 10,
      fatPer100g: 2,
      carbsPer100g: 10,
    );

    final history = [
      // サラダチキン: 3回（最多）
      makeHistory('サラダチキン', 'preset_salad_chicken', DateTime(2026, 5, 1, 12)),
      makeHistory('サラダチキン', 'preset_salad_chicken', DateTime(2026, 5, 2, 12)),
      makeHistory('サラダチキン', 'preset_salad_chicken', DateTime(2026, 5, 3, 12)),
      // 卵: 2回（最新 5/10 — バナナより新しい）
      makeHistory('卵', '12004', DateTime(2026, 5, 1, 8)),
      makeHistory('卵', '12004', DateTime(2026, 5, 10, 8)),
      // バナナ: 2回（最新 5/5）
      makeHistory('バナナ', '07107', DateTime(2026, 5, 4, 8)),
      makeHistory('バナナ', '07107', DateTime(2026, 5, 5, 8)),
      // 家庭料理: クリームシチュー（元は35番目）を2回、味噌汁（元は3番目）を1回
      makeHistory(
        'クリームシチュー',
        'home_dish:クリームシチュー',
        DateTime(2026, 5, 2, 19),
      ),
      makeHistory(
        'クリームシチュー',
        'home_dish:クリームシチュー',
        DateTime(2026, 5, 4, 19),
      ),
      makeHistory('味噌汁', 'home_dish:味噌汁', DateTime(2026, 5, 10, 7)),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: AddMealScreen(
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          chainPresetDatabase: chainDb,
          homeDishPresetDatabase: homeDishDb,
          recentMeals: history,
          customFoods: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 「よく使う食品から選ぶ」の並びを検証
    final basicWrap = find.byKey(const Key('quick_basic_presets_wrap'));
    final basicLabels = tester
        .widgetList<ActionChip>(
          find.descendant(of: basicWrap, matching: find.byType(ActionChip)),
        )
        .map((chip) => (chip.label as Text).data!)
        .toList();
    expect(
      basicLabels.take(5).toList(),
      ['サラダチキン', '卵', 'バナナ', 'ごはん', '食パン'],
    );

    // 「家庭料理プリセット」の並びを検証（35番目のクリームシチューが先頭に浮上する）
    final homeDishSection = find.byKey(const Key('home_dish_presets_section'));
    final homeDishLabels = tester
        .widgetList<ActionChip>(
          find.descendant(
            of: homeDishSection,
            matching: find.byType(ActionChip),
          ),
        )
        .map((chip) => (chip.label as Text).data!)
        .toList();
    expect(
      homeDishLabels.take(4).toList(),
      ['クリームシチュー', '味噌汁', 'キムチ鍋（1人前）', 'カレーライス'],
    );
  });

  testWidgets('検索結果も使用回数→最近使った順で優先され、未記録の候補は従来順のまま後ろに並ぶ', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    Meal makeHistory(String name, String id, DateTime date) => Meal(
      mealType: MealType.dinner,
      foodName: name,
      quantity: 100,
      foodId: id,
      date: date,
      caloriesPer100g: 100,
      proteinPer100g: 10,
      fatPer100g: 2,
      carbsPer100g: 10,
    );

    final history = [
      // 寄せ鍋（JSONではキムチ鍋より後ろ）を2回記録
      makeHistory('寄せ鍋（1人前）', 'home_dish:寄せ鍋（1人前）', DateTime(2026, 5, 1, 19)),
      makeHistory('寄せ鍋（1人前）', 'home_dish:寄せ鍋（1人前）', DateTime(2026, 5, 2, 19)),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: AddMealScreen(
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          chainPresetDatabase: chainDb,
          homeDishPresetDatabase: homeDishDb,
          recentMeals: history,
          customFoods: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 「鍋」で検索すると、2回記録済みの「寄せ鍋（1人前）」が未記録の「キムチ鍋（1人前）」より上に来る
    await tester.enterText(find.byType(TextField).first, '鍋');
    await tester.pumpAndSettle();

    final candidatesCard = find.byKey(const Key('food_search_candidates'));
    final tileTitles = tester
        .widgetList<ListTile>(
          find.descendant(of: candidatesCard, matching: find.byType(ListTile)),
        )
        .map((tile) {
          final row = tile.title! as Row;
          final expanded = row.children.first as Expanded;
          return (expanded.child as Text).data!;
        })
        .toList();

    expect(tileTitles.first, '寄せ鍋（1人前）');
    expect(tileTitles.indexOf('寄せ鍋（1人前）'), lessThan(tileTitles.indexOf('キムチ鍋（1人前）')));
  });

  testWidgets('検索未ヒット時に「推定してプリセットを作る」導線が出て、保存した推定プリセットで食事を記録できる', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final customStorage = CustomFoodStorage();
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
                      chainPresetDatabase: chainDb,
                      homeDishPresetDatabase: homeDishDb,
                      dishTemplateDatabase: dishTemplateDb,
                      customFoodStorage: customStorage,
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

    // 既存DB・プリセットにヒットしない料理名「にぎり寿司」を検索
    await tester.enterText(find.byType(TextField).first, 'にぎり寿司');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('food_search_candidates')), findsNothing);
    expect(
      find.byKey(const Key('search_empty_estimate_card')),
      findsOneWidget,
    );
    expect(find.text('推定してプリセットを作る'), findsOneWidget);

    // 導線をタップして推定画面へ遷移し、そのまま推定プリセットとして保存
    await tester.tap(find.byKey(const Key('open_dish_estimation_button')));
    await tester.pumpAndSettle();

    expect(find.text('料理名から推定プリセット作成'), findsOneWidget);
    expect(find.text('レシピテンプレート（ローカル）'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const Key('save_estimated_preset_button')),
    );
    await tester.tap(find.byKey(const Key('save_estimated_preset_button')));
    await tester.pumpAndSettle();

    // AddMealScreen へ戻り、推定プリセットが選択状態（推定バッジ付き）になっている
    expect(
      find.byKey(const Key('selected_custom_food_estimated_badge')),
      findsOneWidget,
    );
    expect(find.textContaining('カスタム食品（外食）'), findsOneWidget);

    // そのまま保存すると食事記録として返る
    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(savedMeal, isNotNull);
    expect(savedMeal!.foodName, 'にぎり寿司');
    expect(savedMeal!.calories, greaterThan(400));

    // カスタム食品ストレージへ推定フラグ付きで保存されている
    final stored = await customStorage.loadCustomFoods();
    expect(stored.length, 1);
    expect(stored.single.name, 'にぎり寿司');
    expect(stored.single.isEstimated, isTrue);
    expect(stored.single.category, CustomFoodCategory.eatingOut);
  });

  testWidgets('推定プリセットは検索・登録したカスタム食品（よく使う）・使用回数順に乗る', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});

    final presetA = CustomFood.fromServing(
      id: 'custom_est_a',
      name: 'マイプロテイン',
      servingGrams: 30,
      caloriesPerServing: 120,
      proteinPerServing: 24,
      fatPerServing: 1.5,
      carbsPerServing: 3,
      servingLabel: '1杯',
      category: CustomFoodCategory.product,
      isEstimated: false,
    );
    final presetEstimated = CustomFood.fromServing(
      id: 'custom_est_b',
      name: '特製カルボナーラ',
      servingGrams: 350,
      caloriesPerServing: 720,
      proteinPerServing: 26,
      fatPerServing: 30,
      carbsPerServing: 84,
      servingLabel: '1人前',
      category: CustomFoodCategory.eatingOut,
      isEstimated: true,
      estimateNote: 'ローカル推定（テンプレート）',
    );

    final history = [
      Meal(
        mealType: MealType.lunch,
        foodName: presetEstimated.name,
        quantity: 350,
        foodId: presetEstimated.id,
        date: DateTime(2026, 5, 2, 12),
        caloriesPer100g: presetEstimated.caloriesPer100g,
        proteinPer100g: presetEstimated.proteinPer100g,
        fatPer100g: presetEstimated.fatPer100g,
        carbsPer100g: presetEstimated.carbsPer100g,
      ),
      Meal(
        mealType: MealType.dinner,
        foodName: presetEstimated.name,
        quantity: 350,
        foodId: presetEstimated.id,
        date: DateTime(2026, 5, 3, 19),
        caloriesPer100g: presetEstimated.caloriesPer100g,
        proteinPer100g: presetEstimated.proteinPer100g,
        fatPer100g: presetEstimated.fatPer100g,
        carbsPer100g: presetEstimated.carbsPer100g,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: AddMealScreen(
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          chainPresetDatabase: chainDb,
          homeDishPresetDatabase: homeDishDb,
          recentMeals: history,
          customFoods: [presetA, presetEstimated],
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. 「登録したカスタム食品」セクションで使用回数の多い推定プリセットが先頭に来る
    final customSection = find.byKey(
      const Key('registered_custom_foods_section'),
    );
    final customChipLabels = tester
        .widgetList<ActionChip>(
          find.descendant(of: customSection, matching: find.byType(ActionChip)),
        )
        .map((chip) => (chip.label as Text).data!)
        .toList();
    expect(customChipLabels, ['特製カルボナーラ', 'マイプロテイン']);

    // 2. 検索結果にも推定バッジ・カテゴリ付きで表示される
    await tester.enterText(find.byType(TextField).first, '特製カルボナーラ');
    await tester.pumpAndSettle();

    final candidatesCard = find.byKey(const Key('food_search_candidates'));
    expect(candidatesCard, findsOneWidget);
    expect(
      find.descendant(of: candidatesCard, matching: find.text('特製カルボナーラ')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: candidatesCard, matching: find.text('推定')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: candidatesCard, matching: find.textContaining('外食・推定')),
      findsOneWidget,
    );
  });
}

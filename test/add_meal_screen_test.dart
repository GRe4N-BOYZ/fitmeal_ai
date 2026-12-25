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
import 'package:fitmeal_ai/services/food_database.dart';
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
}

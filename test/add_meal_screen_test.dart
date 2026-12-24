import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/screens/meal/add_meal_screen.dart';
import 'package:fitmeal_ai/services/food_database.dart';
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
}

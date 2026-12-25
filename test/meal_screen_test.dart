import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart' show HealthDataType;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/core/theme.dart';
import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/models/pet.dart';
import 'package:fitmeal_ai/screens/main_screen.dart';
import 'package:fitmeal_ai/screens/meal/meal_screen.dart';
import 'package:fitmeal_ai/services/chain_preset_database.dart';
import 'package:fitmeal_ai/services/food_database.dart';
import 'package:fitmeal_ai/services/health_service.dart';
import 'package:fitmeal_ai/services/home_dish_preset_database.dart';
import 'package:fitmeal_ai/services/meal_storage.dart';
import 'package:fitmeal_ai/services/pet_storage.dart';
import 'package:fitmeal_ai/services/unit_preset_database.dart';

class _NoopHealthDataSource implements HealthDataSource {
  @override
  bool isAndroidPlatform = false;

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<bool?> hasPermissions(List<HealthDataType> types) async => false;

  @override
  Future<bool> requestAuthorization(List<HealthDataType> types) async => false;

  @override
  Future<int?> getTotalStepsInInterval(
    DateTime startTime,
    DateTime endTime,
  ) async => null;

  @override
  Future<List<HealthSample>> getSamples({
    required List<HealthDataType> types,
    required DateTime startTime,
    required DateTime endTime,
  }) async => const [];
}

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

  testWidgets('選択した日付の食事と栄養だけを表示し、前日・翌日へ切り替えられる', (
    WidgetTester tester,
  ) async {
    final today = DateTime(2026, 4, 15);
    final yesterdayMeal = Meal(
      type: '夕食',
      foodName: '昨日のサーモン',
      quantity: 100,
      date: DateTime(2026, 4, 14, 19, 0),
      caloriesPer100g: 200,
      proteinPer100g: 20.0,
      fatPer100g: 12.0,
      carbsPer100g: 0.0,
    );
    final todayMeal = Meal(
      type: '昼食',
      foodName: '今日の鶏むね肉',
      quantity: 200,
      date: DateTime(2026, 4, 15, 12, 30),
      caloriesPer100g: 105,
      proteinPer100g: 23.3,
      fatPer100g: 1.9,
      carbsPer100g: 0.1,
    );

    SharedPreferences.setMockInitialValues({
      'meals': [
        jsonEncode(yesterdayMeal.toMap()),
        jsonEncode(todayMeal.toMap()),
      ],
    });

    await tester.pumpWidget(
      MaterialApp(
        home: MealScreen(initialDate: today),
      ),
    );
    await tester.pumpAndSettle();

    // 初期表示は今日: 今日の食事と集計のみ表示される
    expect(find.text('今日の食事'), findsOneWidget);
    expect(find.text('今日の栄養'), findsOneWidget);
    expect(find.text('2026年4月15日（今日）'), findsOneWidget);
    expect(find.text('今日の鶏むね肉'), findsOneWidget);
    expect(find.text('昨日のサーモン'), findsNothing);
    expect(find.text('カロリー  210 kcal'), findsOneWidget);

    // 前日ボタンをタップすると前日の食事・集計に切り替わる
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();

    expect(find.text('4月14日の食事'), findsOneWidget);
    expect(find.text('4月14日の栄養'), findsOneWidget);
    expect(find.text('2026年4月14日'), findsOneWidget);
    expect(find.text('昨日のサーモン'), findsOneWidget);
    expect(find.text('今日の鶏むね肉'), findsNothing);
    expect(find.text('カロリー  200 kcal'), findsOneWidget);

    // 翌日ボタンをタップすると今日に戻る
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();

    expect(find.text('今日の食事'), findsOneWidget);
    expect(find.text('今日の鶏むね肉'), findsOneWidget);
    expect(find.text('昨日のサーモン'), findsNothing);
  });

  testWidgets('4スロットが全幅で並び、区分別合計カロリー・空スロット誘導・下部ボタン廃止が反映されている', (
    WidgetTester tester,
  ) async {
    final today = DateTime(2026, 4, 15);
    final breakfast1 = Meal(
      mealType: MealType.breakfast,
      foodName: 'ごはん',
      quantity: 150,
      date: DateTime(2026, 4, 15, 7, 30),
      caloriesPer100g: 156,
      proteinPer100g: 2.5,
      fatPer100g: 0.3,
      carbsPer100g: 37.1,
    );
    final breakfast2 = Meal(
      mealType: MealType.breakfast,
      foodName: '卵',
      quantity: 50,
      date: DateTime(2026, 4, 15, 7, 35),
      caloriesPer100g: 142,
      proteinPer100g: 12.2,
      fatPer100g: 10.2,
      carbsPer100g: 0.4,
    );

    SharedPreferences.setMockInitialValues({
      'meals': [
        jsonEncode(breakfast1.toMap()),
        jsonEncode(breakfast2.toMap()),
      ],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: MealScreen(
          initialDate: today,
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 4スロットがすべて存在する
    for (final mealType in MealType.values) {
      expect(find.byKey(Key('meal_slot_${mealType.name}')), findsOneWidget);
      expect(find.byKey(Key('add_meal_${mealType.name}')), findsOneWidget);
    }

    // 画面下部の旧全幅追加ボタン「食事を追加」は廃止されている
    expect(find.text('食事を追加'), findsNothing);

    // 朝食スロットに合計カロリー（234 + 71 = 305 kcal）と各食品の量・カロリーが表示される
    final breakfastSlot = find.byKey(const Key('meal_slot_breakfast'));
    expect(
      find.descendant(of: breakfastSlot, matching: find.text('305 kcal')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: breakfastSlot, matching: find.text('ごはん')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: breakfastSlot, matching: find.text('150 g')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: breakfastSlot, matching: find.text('234 kcal')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: breakfastSlot, matching: find.text('71 kcal')),
      findsOneWidget,
    );

    // 空のスロット（昼食・夕食・間食）には「タップして追加」が表示される
    expect(find.text('タップして追加'), findsNWidgets(3));

    // スロットカードが全幅（画面幅 - 左右パディング32px）になっている
    final screenWidth = tester.getSize(find.byType(Scaffold)).width;
    final lunchSlotWidth = tester
        .getSize(find.byKey(const Key('meal_slot_lunch')))
        .width;
    expect(lunchSlotWidth, closeTo(screenWidth - 32, 0.1));
  });

  testWidgets('スロットから追加画面を開くとその区分が初期選択され、保存後にスロットと育成状態が更新される', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: MealScreen(
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 空の昼食スロット（「タップして追加」）をタップして追加画面を開く
    await tester.ensureVisible(find.byKey(const Key('empty_slot_lunch')));
    await tester.tap(find.byKey(const Key('empty_slot_lunch')));
    await tester.pumpAndSettle();

    // 昼食が初期選択された追加画面が開く
    expect(find.text('🍱 昼食を追加'), findsOneWidget);

    // 定番食品「ごはん」を選んで保存
    await tester.tap(find.widgetWithText(ActionChip, 'ごはん'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    // 昼食スロットに「ごはん」が追加されている
    final lunchSlot = find.byKey(const Key('meal_slot_lunch'));
    expect(
      find.descendant(of: lunchSlot, matching: find.text('ごはん')),
      findsOneWidget,
    );

    // 育成コア（applyMeal）が壊れずに経験値が加算されている
    final pet = await PetStorage().loadPetState();
    expect(pet.exp, greaterThan(0));
    expect(pet.streakDays, 1);
  });

  testWidgets('スロット内記録をタップして量・食事区分・日付を編集でき、栄養サマリーとストレージが追随する', (
    WidgetTester tester,
  ) async {
    final today = DateTime(2026, 4, 15);
    final meal = Meal(
      mealType: MealType.breakfast,
      foodName: 'ごはん',
      quantity: 150,
      foodId: '01088',
      date: DateTime(2026, 4, 15, 7, 30),
      caloriesPer100g: 156,
      proteinPer100g: 2.5,
      fatPer100g: 0.3,
      carbsPer100g: 37.1,
    );

    SharedPreferences.setMockInitialValues({
      'meals': [jsonEncode(meal.toMap())],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: MealScreen(
          initialDate: today,
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          chainPresetDatabase: chainDb,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('カロリー  234 kcal'), findsOneWidget);

    // 朝食スロットの「ごはん」をタップして編集シートを開く
    await tester.tap(find.byKey(const Key('meal_item_breakfast_0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('meal_edit_sheet')), findsOneWidget);

    // 区分を昼食、日付を前日（4/14）、量を 200g へ変更して保存
    await tester.tap(find.byKey(const Key('edit_meal_type_lunch')));
    await tester.tap(find.byKey(const Key('edit_meal_date_prev')));
    await tester.enterText(
      find.byKey(const Key('edit_meal_quantity_field')),
      '200',
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const Key('save_edited_meal_button')),
    );
    await tester.tap(find.byKey(const Key('save_edited_meal_button')));
    await tester.pumpAndSettle();

    // 移動先の日付（4月14日）へ追随し、昼食スロットと栄養サマリー（312 kcal）が更新される
    expect(find.text('4月14日の食事'), findsOneWidget);
    expect(find.text('カロリー  312 kcal'), findsOneWidget);

    final lunchSlot = find.byKey(const Key('meal_slot_lunch'));
    expect(
      find.descendant(of: lunchSlot, matching: find.text('ごはん')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: lunchSlot, matching: find.text('200 g')),
      findsOneWidget,
    );

    // ストレージにも更新が反映されている
    final stored = await MealStorage().loadMeals();
    expect(stored.length, 1);
    expect(stored.single.quantity, 200);
    expect(stored.single.mealType, MealType.lunch);
    expect(stored.single.date, DateTime(2026, 4, 14, 7, 30));
  });

  testWidgets('削除は確認ダイアログを挟み、キャンセルなら残り・確定で削除され、育成レベルは下がらない', (
    WidgetTester tester,
  ) async {
    final today = DateTime(2026, 4, 15);
    final meal = Meal(
      mealType: MealType.lunch,
      foodName: '鶏むね肉',
      quantity: 200,
      foodId: '11220',
      date: DateTime(2026, 4, 15, 12, 30),
      caloriesPer100g: 105,
      proteinPer100g: 23.3,
      fatPer100g: 1.9,
      carbsPer100g: 0.1,
    );
    final initialPet = PetState(
      level: 4,
      exp: 65,
      muscle: 12.0,
      stamina: 11.0,
      balance: 10.5,
      streakDays: 5,
      lastRecordDate: DateTime(2026, 4, 15),
    );

    SharedPreferences.setMockInitialValues({
      'meals': [jsonEncode(meal.toMap())],
      'pet_state': jsonEncode(initialPet.toMap()),
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: MealScreen(
          initialDate: today,
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          chainPresetDatabase: chainDb,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('カロリー  210 kcal'), findsOneWidget);

    // 1. 削除ボタン → キャンセルなら記録は残る
    await tester.ensureVisible(find.byKey(const Key('delete_meal_lunch_0')));
    await tester.tap(find.byKey(const Key('delete_meal_lunch_0')));
    await tester.pumpAndSettle();

    expect(find.text('食事記録を削除'), findsOneWidget);
    await tester.tap(find.byKey(const Key('cancel_delete_meal_button')));
    await tester.pumpAndSettle();

    expect(find.text('鶏むね肉'), findsOneWidget);
    expect(find.text('カロリー  210 kcal'), findsOneWidget);

    // 2. スワイプ削除 → 確認ダイアログで「削除する」確定で消える
    await tester.drag(
      find.byKey(const Key('meal_item_lunch_0')),
      const Offset(-500, 0),
    );
    await tester.pumpAndSettle();

    expect(find.text('食事記録を削除'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm_delete_meal_button')));
    await tester.pumpAndSettle();

    expect(find.text('鶏むね肉'), findsNothing);
    expect(find.text('カロリー  0 kcal'), findsOneWidget);
    expect((await MealStorage().loadMeals()), isEmpty);

    // 3. 記録削除しても育成パラメータ（レベル・経験値・連続日数）は巻き戻らない
    final petAfterDelete = await PetStorage().loadPetState();
    expect(petAfterDelete.level, 4);
    expect(petAfterDelete.exp, 65);
    expect(petAfterDelete.streakDays, 5);
    expect(petAfterDelete.muscle, 12.0);
  });

  testWidgets('外食プリセット（重量なし・推定値）は食分表示と推定バッジが付き、食分単位で編集できる', (
    WidgetTester tester,
  ) async {
    final today = DateTime(2026, 4, 15);
    final doria = chainDb.search('ミラノ風ドリア').single;
    final meal = Meal(
      mealType: MealType.dinner,
      foodName: doria.name,
      quantity: doria.quantityForServings(1.0),
      foodId: doria.id,
      date: DateTime(2026, 4, 15, 19, 0),
      caloriesPer100g: doria.caloriesPer100g,
      proteinPer100g: doria.proteinPer100g,
      fatPer100g: doria.fatPer100g,
      carbsPer100g: doria.carbsPer100g,
    );

    SharedPreferences.setMockInitialValues({
      'meals': [jsonEncode(meal.toMap())],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: MealScreen(
          initialDate: today,
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          chainPresetDatabase: chainDb,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final dinnerSlot = find.byKey(const Key('meal_slot_dinner'));
    expect(
      find.descendant(of: dinnerSlot, matching: find.text('1 食分')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dinnerSlot, matching: find.text('推定')),
      findsOneWidget,
    );

    // タップして編集シートを開き、「少なめ」（0.7食分）に変更して保存
    await tester.ensureVisible(find.byKey(const Key('meal_item_dinner_0')));
    await tester.tap(find.byKey(const Key('meal_item_dinner_0')));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ChoiceChip, '少なめ'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const Key('save_edited_meal_button')),
    );
    await tester.tap(find.byKey(const Key('save_edited_meal_button')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: dinnerSlot, matching: find.text('0.7 食分')),
      findsOneWidget,
    );
    // 558 * 0.7 = 390.6 -> 391 kcal
    expect(find.text('カロリー  391 kcal'), findsOneWidget);
  });

  testWidgets('食事タブでの編集・削除がグラフタブのカロリー・PFC集計に追随する', (
    WidgetTester tester,
  ) async {
    final today = DateTime(2026, 4, 15, 12, 0);
    final meal = Meal(
      mealType: MealType.lunch,
      foodName: '牛丼テスト',
      quantity: 100,
      date: today,
      caloriesPer100g: 600,
      proteinPer100g: 20.0,
      fatPer100g: 20.0,
      carbsPer100g: 80.0,
    );

    SharedPreferences.setMockInitialValues({
      'meals': [jsonEncode(meal.toMap())],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: MainScreen(
          initialDate: today,
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          chainPresetDatabase: chainDb,
          healthService: HealthService(dataSource: _NoopHealthDataSource()),
        ),
      ),
    );
    // HomeScreen のキャラ待機アニメーションは継続再生するため、初回描画分だけ進める
    await tester.pump(const Duration(milliseconds: 200));

    // 1. まずグラフタブで編集前の集計（600 kcal/日）を確認
    await tester.tap(find.text('グラフ'));
    await tester.pumpAndSettle();
    expect(find.text('600 kcal/日'), findsOneWidget);

    // 2. 食事タブに戻って量を 100g -> 150g（900 kcal）へ編集
    await tester.tap(find.text('食事'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('meal_item_lunch_0')));
    await tester.tap(find.byKey(const Key('meal_item_lunch_0')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('edit_meal_quantity_field')),
      '150',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const Key('save_edited_meal_button')),
    );
    await tester.tap(find.byKey(const Key('save_edited_meal_button')));
    await tester.pumpAndSettle();

    // 3. グラフタブへ切り替えると 900 kcal/日 に追随している
    await tester.tap(find.text('グラフ'));
    await tester.pumpAndSettle();
    expect(find.text('900 kcal/日'), findsOneWidget);

    // 4. 食事タブに戻って削除するとグラフタブが空状態へ追随する
    await tester.tap(find.text('食事'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('delete_meal_lunch_0')));
    await tester.tap(find.byKey(const Key('delete_meal_lunch_0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm_delete_meal_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('グラフ'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('graph_calories_average')), findsNothing);
    expect(find.text('記録がまだありません'), findsWidgets);
  });

  testWidgets('家庭料理プリセットの記録には推定バッジが表示され、1人前＋量感で編集できる', (
    WidgetTester tester,
  ) async {
    final today = DateTime(2026, 4, 15);
    final kimchi = homeDishDb.search('キムチ鍋').single;
    final meal = Meal(
      mealType: MealType.dinner,
      foodName: kimchi.name,
      quantity: kimchi.quantityForServings(1.0),
      foodId: kimchi.id,
      date: DateTime(2026, 4, 15, 19, 0),
      caloriesPer100g: kimchi.caloriesPer100g,
      proteinPer100g: kimchi.proteinPer100g,
      fatPer100g: kimchi.fatPer100g,
      carbsPer100g: kimchi.carbsPer100g,
    );

    SharedPreferences.setMockInitialValues({
      'meals': [jsonEncode(meal.toMap())],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: MealScreen(
          initialDate: today,
          foodDatabase: foodDb,
          unitPresetDatabase: unitDb,
          chainPresetDatabase: chainDb,
          homeDishPresetDatabase: homeDishDb,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final dinnerSlot = find.byKey(const Key('meal_slot_dinner'));
    expect(
      find.descendant(of: dinnerSlot, matching: find.text('キムチ鍋（1人前）')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dinnerSlot, matching: find.text('推定')),
      findsOneWidget,
    );

    // 編集シートで 1人前 (450g) × 多め（585g）へ更新できる
    await tester.ensureVisible(find.byKey(const Key('meal_item_dinner_0')));
    await tester.tap(find.byKey(const Key('meal_item_dinner_0')));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ChoiceChip, '1人前 (450g)'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '多め'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const Key('save_edited_meal_button')),
    );
    await tester.tap(find.byKey(const Key('save_edited_meal_button')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: dinnerSlot, matching: find.text('585 g')),
      findsOneWidget,
    );
    // 450 * 1.3 = 585 kcal
    expect(find.text('カロリー  585 kcal'), findsOneWidget);
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/core/theme.dart';
import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/screens/meal/meal_screen.dart';
import 'package:fitmeal_ai/services/food_database.dart';
import 'package:fitmeal_ai/services/pet_storage.dart';
import 'package:fitmeal_ai/services/unit_preset_database.dart';

void main() {
  final foodDb = FoodDatabase.parse(
    File('assets/foods.json').readAsStringSync(),
  );
  final unitDb = UnitPresetDatabase.parse(
    File('assets/units.json').readAsStringSync(),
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
}

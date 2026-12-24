import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/screens/meal/meal_screen.dart';

void main() {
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
}

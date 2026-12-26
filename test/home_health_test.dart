import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart' show HealthDataType;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/core/theme.dart';
import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/models/pet.dart';
import 'package:fitmeal_ai/models/weight_record.dart';
import 'package:fitmeal_ai/models/workout.dart';
import 'package:fitmeal_ai/screens/home/home_screen.dart';
import 'package:fitmeal_ai/services/health_service.dart';
import 'package:fitmeal_ai/services/weight_storage.dart';

class _MockHealthDataSource implements HealthDataSource {
  @override
  bool isAndroidPlatform = true;

  bool available;
  bool permitted;
  bool authResult;
  int? steps;
  List<HealthSample> samples;
  int authRequests = 0;

  _MockHealthDataSource({
    this.available = true,
    this.permitted = true,
    this.authResult = true,
    this.steps,
    this.samples = const [],
  });

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool?> hasPermissions(List<HealthDataType> types) async => permitted;

  @override
  Future<bool> requestAuthorization(List<HealthDataType> types) async {
    authRequests += 1;
    if (authResult) {
      permitted = true;
    }
    return authResult;
  }

  @override
  Future<int?> getTotalStepsInInterval(
    DateTime startTime,
    DateTime endTime,
  ) async => steps;

  @override
  Future<List<HealthSample>> getSamples({
    required List<HealthDataType> types,
    required DateTime startTime,
    required DateTime endTime,
  }) async {
    return samples.where((s) => types.contains(s.type)).toList();
  }
}

void main() {
  final now = DateTime(2026, 4, 15, 19, 0);

  group('HomeScreen リッチ化・ヘルスコネクト連携・体重手入力', () {
    testWidgets('未連携時はダミー固定値がなく「未連携」が表示され、カロリー収支は非表示になる', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final unlinkedService = HealthService(
        dataSource: _MockHealthDataSource(available: false, permitted: false),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: HomeScreen(
            initialDate: now,
            healthService: unlinkedService,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // 旧ダミー固定値がすべて廃止されていること
      expect(find.text('68.4 kg'), findsNothing);
      expect(find.text('8,120 歩'), findsNothing);
      expect(find.text('7時間15分'), findsNothing);

      // 体重・歩数・睡眠・消費カロリーが「未連携」表示になること
      expect(find.text('未連携'), findsNWidgets(4));

      // 消費カロリーが取れないためカロリー収支カードは表示されないこと
      expect(find.byKey(const Key('home_calorie_balance_card')), findsNothing);

      // パラメータ3本バーと週間カレンダーが表示されること
      expect(find.byKey(const Key('home_parameters_card')), findsOneWidget);
      expect(find.byKey(const Key('param_bar_muscle')), findsOneWidget);
      expect(find.byKey(const Key('param_bar_stamina')), findsOneWidget);
      expect(find.byKey(const Key('param_bar_balance')), findsOneWidget);
      expect(find.byKey(const Key('home_weekly_calendar_card')), findsOneWidget);
      expect(find.text('0 / 7日'), findsOneWidget);
    });

    testWidgets('ヘルスコネクトの実データ（体重・歩数・睡眠・消費カロリー）とカロリー収支が表示される', (
      WidgetTester tester,
    ) async {
      final todayMeal = Meal(
        mealType: MealType.lunch,
        foodName: '鶏むね肉定食',
        quantity: 300,
        date: DateTime(2026, 4, 15, 12, 30),
        caloriesPer100g: 250,
        proteinPer100g: 20,
        fatPer100g: 8,
        carbsPer100g: 25,
      ); // 750 kcal

      final savedPet = PetState(
        level: 3,
        exp: 40,
        muscle: 14.2,
        stamina: 8.5,
        balance: 9.0,
        streakDays: 2,
        lastRecordDate: DateTime(2026, 4, 15),
      );

      SharedPreferences.setMockInitialValues({
        'pet_state': jsonEncode(savedPet.toMap()),
        'meals': [jsonEncode(todayMeal.toMap())],
      });

      final mockDataSource = _MockHealthDataSource(
        available: true,
        permitted: true,
        steps: 9320,
        samples: [
          HealthSample(
            type: HealthDataType.WEIGHT,
            value: 67.2,
            dateFrom: DateTime(2026, 4, 14, 7, 0),
            dateTo: DateTime(2026, 4, 14, 7, 0),
          ),
          HealthSample(
            type: HealthDataType.WEIGHT,
            value: 66.8,
            dateFrom: DateTime(2026, 4, 15, 7, 0),
            dateTo: DateTime(2026, 4, 15, 7, 0),
          ),
          HealthSample(
            type: HealthDataType.BODY_FAT_PERCENTAGE,
            value: 17.4,
            dateFrom: DateTime(2026, 4, 15, 7, 1),
            dateTo: DateTime(2026, 4, 15, 7, 1),
          ),
          HealthSample(
            type: HealthDataType.SLEEP_SESSION,
            value: 390,
            dateFrom: DateTime(2026, 4, 15, 0, 0),
            dateTo: DateTime(2026, 4, 15, 6, 30),
          ),
          HealthSample(
            type: HealthDataType.TOTAL_CALORIES_BURNED,
            value: 2000,
            dateFrom: DateTime(2026, 4, 15, 0, 0),
            dateTo: DateTime(2026, 4, 15, 19, 0),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: HomeScreen(
            initialDate: now,
            healthService: HealthService(dataSource: mockDataSource),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // 実データ表示
      expect(find.text('66.8 kg'), findsOneWidget);
      expect(find.text('自動'), findsOneWidget);
      expect(find.text('前回比 -0.4 kg・体脂肪率 17.4%'), findsOneWidget);
      expect(find.text('9,320 歩'), findsOneWidget);
      expect(find.text('6時間30分'), findsOneWidget);
      expect(find.text('2,000 kcal'), findsWidgets);

      // カロリー収支カード（摂取 750 - 消費 2,000 = -1,250 kcal）
      expect(
        find.byKey(const Key('home_calorie_balance_card')),
        findsOneWidget,
      );
      expect(find.text('-1,250 kcal'), findsOneWidget);

      // 今日の食事カードに実データ（昼食 750 kcal、他は未記録）が反映されている
      expect(find.text('750 kcal'), findsWidgets);
    });

    testWidgets('体重カードをタップして手入力すると「手入力」出典と前回比が反映され保存される', (
      WidgetTester tester,
    ) async {
      final earlierAuto = HealthSample(
        type: HealthDataType.WEIGHT,
        value: 68.0,
        dateFrom: DateTime(2026, 4, 15, 7, 0),
        dateTo: DateTime(2026, 4, 15, 7, 0),
      );
      SharedPreferences.setMockInitialValues({});

      final healthService = HealthService(
        dataSource: _MockHealthDataSource(
          available: true,
          permitted: true,
          samples: [earlierAuto],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: HomeScreen(
            initialDate: now,
            healthService: healthService,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // 初期は自動同期の 68.0 kg
      expect(find.text('68.0 kg'), findsOneWidget);
      expect(find.text('自動'), findsOneWidget);

      // 体重カードをタップして入力ダイアログを開く
      await tester.ensureVisible(find.byKey(const Key('home_weight_card')));
      await tester.tap(find.byKey(const Key('home_weight_card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('体重を記録'), findsOneWidget);

      // 空入力で保存するとバリデーションメッセージが出る
      await tester.tap(find.byKey(const Key('weight_save_button')));
      await tester.pump();
      expect(find.text('体重は 0 より大きい数値で入力してください'), findsOneWidget);

      // 有効な体重・体脂肪率を入力して保存（now=19:00 なので自動同期7:00より新しい）
      await tester.enterText(find.byKey(const Key('weight_input_field')), '67.5');
      await tester.enterText(
        find.byKey(const Key('body_fat_input_field')),
        '18.5',
      );
      await tester.tap(find.byKey(const Key('weight_save_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // 手入力の方が新しいので「手入力」・前回比 -0.5 kg・体脂肪率 18.5% に更新される
      expect(find.text('67.5 kg'), findsOneWidget);
      expect(find.text('手入力'), findsOneWidget);
      expect(find.text('前回比 -0.5 kg・体脂肪率 18.5%'), findsOneWidget);

      // SharedPreferences に保存されていることも確認
      final stored = await WeightStorage().loadRecords();
      expect(stored.length, 1);
      expect(stored.first.weightKg, 67.5);
      expect(stored.first.bodyFatPercent, 18.5);
      expect(stored.first.source, WeightSource.manual);
    });

    testWidgets('週間カレンダーで直近7日のうち食事記録がある日だけに印が付く', (
      WidgetTester tester,
    ) async {
      final meals = [
        Meal(
          mealType: MealType.breakfast,
          foodName: 'ごはん',
          quantity: 150,
          date: DateTime(2026, 4, 15, 8, 0), // 今日
          caloriesPer100g: 156,
          proteinPer100g: 2.5,
          fatPer100g: 0.3,
          carbsPer100g: 37.1,
        ),
        Meal(
          mealType: MealType.dinner,
          foodName: '鮭',
          quantity: 100,
          date: DateTime(2026, 4, 13, 19, 0), // 2日前
          caloriesPer100g: 133,
          proteinPer100g: 22.3,
          fatPer100g: 4.1,
          carbsPer100g: 0.1,
        ),
        Meal(
          mealType: MealType.lunch,
          foodName: 'うどん',
          quantity: 200,
          date: DateTime(2026, 4, 9, 12, 0), // 6日前（直近7日の先頭）
          caloriesPer100g: 95,
          proteinPer100g: 2.6,
          fatPer100g: 0.4,
          carbsPer100g: 20.8,
        ),
        Meal(
          mealType: MealType.lunch,
          foodName: '過去データ',
          quantity: 100,
          date: DateTime(2026, 4, 8, 12, 0), // 7日前（範囲外）
          caloriesPer100g: 100,
          proteinPer100g: 5,
          fatPer100g: 2,
          carbsPer100g: 15,
        ),
      ];

      SharedPreferences.setMockInitialValues({
        'meals': meals.map((m) => jsonEncode(m.toMap())).toList(),
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: HomeScreen(
            initialDate: now,
            healthService: HealthService(
              dataSource: _MockHealthDataSource(available: false),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('3 / 7日'), findsOneWidget);
      expect(find.byKey(const Key('weekly_day_recorded_2026-04-09')), findsOneWidget);
      expect(find.byKey(const Key('weekly_day_empty_2026-04-10')), findsOneWidget);
      expect(find.byKey(const Key('weekly_day_empty_2026-04-11')), findsOneWidget);
      expect(find.byKey(const Key('weekly_day_empty_2026-04-12')), findsOneWidget);
      expect(find.byKey(const Key('weekly_day_recorded_2026-04-13')), findsOneWidget);
      expect(find.byKey(const Key('weekly_day_empty_2026-04-14')), findsOneWidget);
      expect(find.byKey(const Key('weekly_day_recorded_2026-04-15')), findsOneWidget);
    });

    testWidgets('ヘルスコネクト連携ボタンをタップすると権限リクエスト後に実データが反映される', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final mockDataSource = _MockHealthDataSource(
        available: true,
        permitted: false,
        authResult: true,
        steps: 5200,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: HomeScreen(
            initialDate: now,
            healthService: HealthService(dataSource: mockDataSource),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('ヘルスコネクト連携'), findsOneWidget);
      expect(find.text('5,200 歩'), findsNothing);

      await tester.ensureVisible(
        find.byKey(const Key('health_connect_sync_button')),
      );
      await tester.tap(find.byKey(const Key('health_connect_sync_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(mockDataSource.authRequests, 1);
      expect(find.text('5,200 歩'), findsOneWidget);
      expect(find.text('同期更新'), findsOneWidget);
    });

    testWidgets('ヘルスコネクト未連携でも筋トレ実績があれば推定消費カロリーが収支・消費カードに連携される', (
      WidgetTester tester,
    ) async {
      final todayMeal = Meal(
        mealType: MealType.lunch,
        foodName: '鶏むね肉定食',
        quantity: 200,
        date: DateTime(2026, 4, 15, 12, 30),
        caloriesPer100g: 250,
        proteinPer100g: 20,
        fatPer100g: 8,
        carbsPer100g: 25,
      ); // 500 kcal
      final todayWorkout = Workout(
        exerciseName: 'ベンチプレス',
        weight: 60,
        reps: 10,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 15, 18, 0),
      ); // 65kg仮定 -> 約31 kcal

      SharedPreferences.setMockInitialValues({
        'meals': [jsonEncode(todayMeal.toMap())],
        'workouts': [jsonEncode(todayWorkout.toMap())],
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: HomeScreen(
            initialDate: now,
            healthService: HealthService(
              dataSource: _MockHealthDataSource(available: false),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // カロリー収支カードが「推定」表示付きで出現する（500 - 31 = +469 kcal）
      expect(
        find.byKey(const Key('home_calorie_balance_card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('calorie_balance_estimated_badge')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('calorie_balance_estimate_note')),
        findsOneWidget,
      );
      expect(find.text('+469 kcal'), findsOneWidget);
      expect(find.textContaining('体重65kg仮定'), findsWidgets);
      expect(find.text('約 31 kcal'), findsWidgets);
    });

    testWidgets('ヘルスコネクト連携済み＋筋トレ実績ありのときは二重計上せず筋トレ推定を内訳表示する', (
      WidgetTester tester,
    ) async {
      final todayMeal = Meal(
        mealType: MealType.lunch,
        foodName: '鶏むね肉定食',
        quantity: 300,
        date: DateTime(2026, 4, 15, 12, 30),
        caloriesPer100g: 250,
        proteinPer100g: 20,
        fatPer100g: 8,
        carbsPer100g: 25,
      ); // 750 kcal
      final todayWorkout = Workout(
        exerciseName: 'アブローラー',
        weight: 0,
        reps: 10,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 15, 18, 0),
        isBodyweight: true,
      );

      SharedPreferences.setMockInitialValues({
        'meals': [jsonEncode(todayMeal.toMap())],
        'workouts': [jsonEncode(todayWorkout.toMap())],
      });

      final mockDataSource = _MockHealthDataSource(
        available: true,
        permitted: true,
        samples: [
          HealthSample(
            type: HealthDataType.WEIGHT,
            value: 70.0,
            dateFrom: DateTime(2026, 4, 15, 7, 0),
            dateTo: DateTime(2026, 4, 15, 7, 0),
          ),
          HealthSample(
            type: HealthDataType.TOTAL_CALORIES_BURNED,
            value: 2000,
            dateFrom: DateTime(2026, 4, 15, 0, 0),
            dateTo: DateTime(2026, 4, 15, 19, 0),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: HomeScreen(
            initialDate: now,
            healthService: HealthService(dataSource: mockDataSource),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // 主値は Health Connect の 2,000 kcal（750 - 2000 = -1,250 kcal）
      expect(find.text('-1,250 kcal'), findsOneWidget);
      // 筋トレ推定が内訳として表示され、体重70.0kg（自動）が反映されている
      expect(
        find.byKey(const Key('calorie_balance_workout_breakdown')),
        findsOneWidget,
      );
      expect(find.textContaining('うち筋トレ推定 約 21 kcal'), findsWidgets);
      expect(find.textContaining('体重70.0kg（自動）'), findsWidgets);
    });

    testWidgets('有酸素運動の推定消費カロリーもホーム画面の収支・消費カードへ連携される', (
      WidgetTester tester,
    ) async {
      final todayMeal = Meal(
        mealType: MealType.lunch,
        foodName: '鶏むね肉定食',
        quantity: 200,
        date: DateTime(2026, 4, 15, 12, 30),
        caloriesPer100g: 250,
        proteinPer100g: 20,
        fatPer100g: 8,
        carbsPer100g: 25,
      ); // 500 kcal
      // ランニング 30分 (METs 8.3, 65kg仮定) -> 約 283 kcal
      final todayRun = Workout(
        exerciseName: 'ランニング',
        date: DateTime(2026, 4, 15, 7, 30),
        isCardio: true,
        durationMinutes: 30,
        distanceKm: 5.0,
      );

      SharedPreferences.setMockInitialValues({
        'meals': [jsonEncode(todayMeal.toMap())],
        'workouts': [jsonEncode(todayRun.toMap())],
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: HomeScreen(
            initialDate: now,
            healthService: HealthService(
              dataSource: _MockHealthDataSource(available: false),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // 収支: 500 - 283 = +217 kcal、ラベルは「有酸素から推定」
      expect(
        find.byKey(const Key('home_calorie_balance_card')),
        findsOneWidget,
      );
      expect(find.text('+217 kcal'), findsOneWidget);
      expect(find.text('約 283 kcal'), findsWidgets);
      expect(find.textContaining('有酸素から推定'), findsWidgets);
    });
  });
}

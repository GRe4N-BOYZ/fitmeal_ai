import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart' show HealthDataType;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/core/theme.dart';
import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/models/weight_record.dart';
import 'package:fitmeal_ai/models/workout.dart';
import 'package:fitmeal_ai/screens/graph/graph_screen.dart';
import 'package:fitmeal_ai/services/health_service.dart';
import 'package:fitmeal_ai/widgets/charts.dart';

class _StubHealthDataSource implements HealthDataSource {
  @override
  bool isAndroidPlatform = true;

  final bool available;
  final bool permitted;
  final bool hangOnRead;
  final List<HealthSample> samples;

  _StubHealthDataSource({
    this.available = true,
    this.permitted = true,
    this.hangOnRead = false,
    this.samples = const [],
  });

  @override
  Future<bool> isAvailable() async {
    if (hangOnRead) {
      return Completer<bool>().future;
    }
    return available;
  }

  @override
  Future<bool?> hasPermissions(List<HealthDataType> types) async {
    if (hangOnRead) {
      return Completer<bool?>().future;
    }
    return permitted;
  }

  @override
  Future<bool> requestAuthorization(List<HealthDataType> types) async =>
      permitted;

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
  }) async {
    return samples.where((s) => types.contains(s.type)).toList();
  }
}

void main() {
  final referenceDate = DateTime(2026, 4, 15, 19, 0);

  group('GraphScreen（健康ダッシュボード）', () {
    testWidgets('記録がすべて空のとき、4カードすべてが空状態（「記録がまだありません」）になる', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final healthService = HealthService(
        dataSource: _StubHealthDataSource(available: false, permitted: false),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: GraphScreen(
            initialDate: referenceDate,
            healthService: healthService,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 4つのダッシュボードカードが表示されること
      expect(find.byKey(const Key('graph_calories_card')), findsOneWidget);
      expect(find.byKey(const Key('graph_pfc_card')), findsOneWidget);
      expect(find.byKey(const Key('graph_weight_card')), findsOneWidget);
      expect(find.byKey(const Key('graph_workout_card')), findsOneWidget);

      // 4カードすべて空状態であること
      expect(find.text('記録がまだありません'), findsNWidgets(4));

      // 睡眠・歩数カードは今回のスコープ外のため存在しないこと
      expect(find.textContaining('睡眠'), findsNothing);
      expect(find.textContaining('歩数'), findsNothing);
    });

    testWidgets('食事・体重（手入力＋Health Connect）・筋トレの記録が集計され、7日/30日切替で更新される', (
      WidgetTester tester,
    ) async {
      final meals = [
        // 7日以内: 4/14（1800 kcal, P90, F50, C240）
        Meal(
          mealType: MealType.lunch,
          foodName: '鶏むね定食',
          quantity: 1000,
          date: DateTime(2026, 4, 14, 12, 0),
          caloriesPer100g: 180,
          proteinPer100g: 9.0,
          fatPer100g: 5.0,
          carbsPer100g: 24.0,
        ),
        // 7日以内: 4/15（2200 kcal, P110, F60, C280）
        Meal(
          mealType: MealType.dinner,
          foodName: 'サーモン丼',
          quantity: 1000,
          date: DateTime(2026, 4, 15, 18, 30),
          caloriesPer100g: 220,
          proteinPer100g: 11.0,
          fatPer100g: 6.0,
          carbsPer100g: 28.0,
        ),
        // 30日以内・7日外: 4/1（1400 kcal, P70, F40, C180）
        Meal(
          mealType: MealType.lunch,
          foodName: '軽めの食事',
          quantity: 1000,
          date: DateTime(2026, 4, 1, 12, 0),
          caloriesPer100g: 140,
          proteinPer100g: 7.0,
          fatPer100g: 4.0,
          carbsPer100g: 18.0,
        ),
      ];

      final workouts = [
        // 7日以内: 4/15（volume = 3000）
        Workout(
          exerciseName: 'ベンチプレス',
          weight: 100,
          reps: 10,
          sets: 3,
          rir: 2,
          date: DateTime(2026, 4, 15, 17, 0),
        ),
        // 30日以内・7日外: 4/2（volume = 5000）
        Workout(
          exerciseName: 'スクワット',
          weight: 100,
          reps: 10,
          sets: 5,
          rir: 1,
          date: DateTime(2026, 4, 2, 17, 0),
        ),
      ];

      final manualWeights = [
        // 30日以内・7日外: 4/1（69.0 kg）
        WeightRecord(
          weightKg: 69.0,
          bodyFatPercent: 19.5,
          recordedAt: DateTime(2026, 4, 1, 8, 0),
          source: WeightSource.manual,
        ),
        // 7日以内: 4/10（68.0 kg）
        WeightRecord(
          weightKg: 68.0,
          bodyFatPercent: 18.8,
          recordedAt: DateTime(2026, 4, 10, 8, 0),
          source: WeightSource.manual,
        ),
      ];

      SharedPreferences.setMockInitialValues({
        'meals': meals.map((m) => jsonEncode(m.toMap())).toList(),
        'workouts': workouts.map((w) => jsonEncode(w.toMap())).toList(),
        'weight_records': manualWeights
            .map((w) => jsonEncode(w.toMap()))
            .toList(),
      });

      // Health Connect の最新体重（4/15: 67.2 kg、体脂肪率 18.1%）を末尾に含める
      final healthService = HealthService(
        dataSource: _StubHealthDataSource(
          available: true,
          permitted: true,
          samples: [
            HealthSample(
              type: HealthDataType.WEIGHT,
              value: 67.2,
              dateFrom: DateTime(2026, 4, 15, 7, 30),
              dateTo: DateTime(2026, 4, 15, 7, 30),
            ),
            HealthSample(
              type: HealthDataType.BODY_FAT_PERCENTAGE,
              value: 18.1,
              dateFrom: DateTime(2026, 4, 15, 7, 31),
              dateTo: DateTime(2026, 4, 15, 7, 31),
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: GraphScreen(
            initialDate: referenceDate,
            healthService: healthService,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 初期（7日表示）の検証
      expect(find.text('対象期間: 4/9 〜 4/15'), findsOneWidget);
      expect(find.text('記録がまだありません'), findsNothing);

      // カロリー: (1800 + 2200) / 2 = 2,000 kcal/日
      expect(find.text('2,000 kcal/日'), findsOneWidget);

      // PFC平均: P 100.0 g, F 55.0 g, C 260.0 g
      expect(find.text('100.0 g'), findsOneWidget);
      expect(find.text('55.0 g'), findsOneWidget);
      expect(find.text('260.0 g'), findsOneWidget);

      // 体重: 最新 67.2 kg（Health Connect）、7日変化 67.2 - 68.0 = -0.8 kg、体脂肪率 18.1%
      expect(find.text('67.2 kg'), findsOneWidget);
      expect(find.text('期間変化 -0.8 kg'), findsOneWidget);
      expect(find.text('体脂肪率 18.1%'), findsOneWidget);

      // 筋トレ: 7日以内は 3,000 kg（1日）
      expect(find.text('3,000 kg/実施日'), findsOneWidget);
      expect(find.text('合計 3,000 kg'), findsOneWidget);

      // 各グラフが描画されていること
      expect(find.byType(SimpleBarChart), findsNWidgets(2));
      expect(find.byType(StackedPfcBarChart), findsOneWidget);
      expect(find.byType(SimpleLineChart), findsOneWidget);

      // 30日表示へ切り替え
      await tester.tap(find.byKey(const Key('graph_period_30')));
      await tester.pumpAndSettle();

      expect(find.text('対象期間: 3/17 〜 4/15'), findsOneWidget);

      // カロリー: (1800 + 2200 + 1400) / 3 = 1,800 kcal/日
      expect(find.text('1,800 kcal/日'), findsOneWidget);

      // PFC平均: P (90+110+70)/3 = 90.0 g
      expect(find.text('90.0 g'), findsOneWidget);

      // 体重: 30日変化 67.2 - 69.0 = -1.8 kg
      expect(find.text('期間変化 -1.8 kg'), findsOneWidget);

      // 筋トレ: (3000 + 5000) / 2 = 4,000 kg/実施日、合計 8,000 kg
      expect(find.text('4,000 kg/実施日'), findsOneWidget);
      expect(find.text('合計 8,000 kg'), findsOneWidget);
    });

    testWidgets('一部のみ記録があるとき、記録のないカードだけ空状態になり、4カードが仕様順で並ぶ', (
      WidgetTester tester,
    ) async {
      final meal = Meal(
        mealType: MealType.lunch,
        foodName: '親子丼',
        quantity: 300,
        date: DateTime(2026, 4, 15, 12, 0),
        caloriesPer100g: 200,
        proteinPer100g: 10,
        fatPer100g: 5,
        carbsPer100g: 28,
      );

      SharedPreferences.setMockInitialValues({
        'meals': [jsonEncode(meal.toMap())],
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: GraphScreen(
            initialDate: referenceDate,
            healthService: HealthService(
              dataSource: _StubHealthDataSource(available: false),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 食事あり・体重なし・筋トレなし → 空状態は体重と筋トレの2カードのみ
      expect(find.text('600 kcal/日'), findsOneWidget);
      expect(find.text('記録がまだありません'), findsNWidgets(2));

      // カードが上から カロリー → PFC → 体重 → 筋トレボリューム の順で並んでいること
      final calY = tester
          .getTopLeft(find.byKey(const Key('graph_calories_card')))
          .dy;
      final pfcY = tester
          .getTopLeft(find.byKey(const Key('graph_pfc_card')))
          .dy;
      final weightY = tester
          .getTopLeft(find.byKey(const Key('graph_weight_card')))
          .dy;
      final workoutY = tester
          .getTopLeft(find.byKey(const Key('graph_workout_card')))
          .dy;
      expect(calY, lessThan(pfcY));
      expect(pfcY, lessThan(weightY));
      expect(weightY, lessThan(workoutY));
    });

    testWidgets('HealthService が応答しない環境でもローディングで固まらずローカルデータを表示できる', (
      WidgetTester tester,
    ) async {
      final meal = Meal(
        mealType: MealType.dinner,
        foodName: '鮭定食',
        quantity: 200,
        date: DateTime(2026, 4, 15, 18, 0),
        caloriesPer100g: 250,
        proteinPer100g: 15,
        fatPer100g: 6,
        carbsPer100g: 30,
      );
      final manualWeight = WeightRecord(
        weightKg: 67.5,
        recordedAt: DateTime(2026, 4, 15, 8, 0),
        source: WeightSource.manual,
      );

      SharedPreferences.setMockInitialValues({
        'meals': [jsonEncode(meal.toMap())],
        'weight_records': [jsonEncode(manualWeight.toMap())],
      });

      final hangingHealthService = HealthService(
        dataSource: _StubHealthDataSource(hangOnRead: true),
        readTimeout: const Duration(milliseconds: 50),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: GraphScreen(
            initialDate: referenceDate,
            healthService: hangingHealthService,
          ),
        ),
      );
      // タイムアウト前でもローディングで固まらずローカルデータが描画されること
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byKey(const Key('graph_calories_card')), findsOneWidget);
      expect(find.text('500 kcal/日'), findsOneWidget);
      expect(find.text('67.5 kg'), findsOneWidget);

      // タイムアウト完了後も正常に表示を維持すること
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('500 kcal/日'), findsOneWidget);
      expect(find.text('67.5 kg'), findsOneWidget);
    });

    testWidgets('デフォルトの HealthService（非対応環境）のまま開いても固まらず4カードが表示される', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: GraphScreen(initialDate: referenceDate),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byKey(const Key('graph_calories_card')), findsOneWidget);
      expect(find.byKey(const Key('graph_pfc_card')), findsOneWidget);
      expect(find.byKey(const Key('graph_weight_card')), findsOneWidget);
      expect(find.byKey(const Key('graph_workout_card')), findsOneWidget);
    });
  });
}

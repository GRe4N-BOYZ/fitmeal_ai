import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/models/weight_record.dart';
import 'package:fitmeal_ai/models/workout.dart';
import 'package:fitmeal_ai/services/stats_service.dart';

void main() {
  final referenceDate = DateTime(2026, 4, 15, 19, 30);

  group('buildDateRange', () {
    test('基準日を末尾とする直近N日分の日付を古い順で返す', () {
      final range = buildDateRange(referenceDate, 7);

      expect(range.length, 7);
      expect(range.first, DateTime(2026, 4, 9));
      expect(range.last, DateTime(2026, 4, 15));
    });

    test('月跨ぎ（30日）でも日付ズレなく連続した日付を返す', () {
      final range = buildDateRange(DateTime(2026, 4, 15), 30);

      expect(range.length, 30);
      expect(range.first, DateTime(2026, 3, 17));
      expect(range.last, DateTime(2026, 4, 15));
    });

    test('days <= 0 のときは空リストを返す', () {
      expect(buildDateRange(referenceDate, 0), isEmpty);
      expect(buildDateRange(referenceDate, -3), isEmpty);
    });
  });

  group('aggregateDailyNutrition', () {
    test('直近N日の日別カロリー・PFCを合算し、記録なしの日は0になる', () {
      final meals = [
        // 基準日（2食分合算）
        Meal(
          mealType: MealType.breakfast,
          foodName: 'ごはん',
          quantity: 150, // 1.5倍
          date: DateTime(2026, 4, 15, 8, 0),
          caloriesPer100g: 160,
          proteinPer100g: 2.5,
          fatPer100g: 0.3,
          carbsPer100g: 37.0,
        ),
        Meal(
          mealType: MealType.lunch,
          foodName: '鶏むね肉',
          quantity: 200, // 2.0倍
          date: DateTime(2026, 4, 15, 12, 30),
          caloriesPer100g: 110,
          proteinPer100g: 23.0,
          fatPer100g: 1.5,
          carbsPer100g: 0.0,
        ),
        // 3日前（4/12）
        Meal(
          mealType: MealType.dinner,
          foodName: '鮭の塩焼き',
          quantity: 100,
          date: DateTime(2026, 4, 12, 19, 0),
          caloriesPer100g: 140,
          proteinPer100g: 22.0,
          fatPer100g: 4.5,
          carbsPer100g: 0.2,
        ),
        // 期間外（過去: 4/8、未来: 4/16）は除外される
        Meal(
          mealType: MealType.lunch,
          foodName: '過去の食事',
          quantity: 100,
          date: DateTime(2026, 4, 8, 12, 0),
          caloriesPer100g: 500,
          proteinPer100g: 20,
          fatPer100g: 10,
          carbsPer100g: 60,
        ),
        Meal(
          mealType: MealType.lunch,
          foodName: '未来の食事',
          quantity: 100,
          date: DateTime(2026, 4, 16, 12, 0),
          caloriesPer100g: 500,
          proteinPer100g: 20,
          fatPer100g: 10,
          carbsPer100g: 60,
        ),
      ];

      final stats = aggregateDailyNutrition(
        meals: meals,
        referenceDate: referenceDate,
        days: 7,
      );

      expect(stats.length, 7);
      expect(stats.first.date, DateTime(2026, 4, 9));
      expect(stats.last.date, DateTime(2026, 4, 15));

      // 記録なしの日はすべて 0
      expect(stats[0].hasRecord, isFalse);
      expect(stats[0].calories, 0);
      expect(stats[0].protein, 0);
      expect(stats[0].fat, 0);
      expect(stats[0].carbs, 0);

      // 4/12（index 3）
      expect(stats[3].date, DateTime(2026, 4, 12));
      expect(stats[3].hasRecord, isTrue);
      expect(stats[3].calories, closeTo(140, 0.001));
      expect(stats[3].protein, closeTo(22.0, 0.001));
      expect(stats[3].fat, closeTo(4.5, 0.001));
      expect(stats[3].carbs, closeTo(0.2, 0.001));

      // 4/15（index 6）: ごはん(240kcal) + 鶏むね肉(220kcal) = 460kcal
      expect(stats[6].date, DateTime(2026, 4, 15));
      expect(stats[6].calories, closeTo(460, 0.001));
      expect(stats[6].protein, closeTo(3.75 + 46.0, 0.001));
      expect(stats[6].fat, closeTo(0.45 + 3.0, 0.001));
      expect(stats[6].carbs, closeTo(55.5, 0.001));
    });

    test('食事記録が空のときは全日0のリストを返す', () {
      final stats = aggregateDailyNutrition(
        meals: const [],
        referenceDate: referenceDate,
        days: 7,
      );

      expect(stats.length, 7);
      expect(stats.every((s) => !s.hasRecord && s.calories == 0), isTrue);
    });
  });

  group('aggregateDailyWorkoutVolume', () {
    test('直近N日の日別筋トレ総ボリュームを合算し、期間外を除外する', () {
      final workouts = [
        Workout(
          exerciseName: 'ベンチプレス',
          weight: 60,
          reps: 10,
          sets: 3, // 1800
          rir: 2,
          date: DateTime(2026, 4, 15, 18, 0),
        ),
        Workout(
          exerciseName: 'ダンベルフライ',
          weight: 15,
          reps: 12,
          sets: 3, // 540
          rir: 1,
          date: DateTime(2026, 4, 15, 18, 30),
        ),
        Workout(
          exerciseName: 'スクワット',
          weight: 80,
          reps: 8,
          sets: 4, // 2560
          rir: 2,
          date: DateTime(2026, 4, 10, 17, 0),
        ),
        // 期間外（4/8）
        Workout(
          exerciseName: 'デッドリフト',
          weight: 100,
          reps: 5,
          sets: 3,
          rir: 1,
          date: DateTime(2026, 4, 8, 17, 0),
        ),
      ];

      final stats = aggregateDailyWorkoutVolume(
        workouts: workouts,
        referenceDate: referenceDate,
        days: 7,
      );

      expect(stats.length, 7);
      // 4/9 は記録なし
      expect(stats[0].totalVolume, 0);
      expect(stats[0].workoutCount, 0);
      expect(stats[0].hasRecord, isFalse);

      // 4/10（index 1）
      expect(stats[1].date, DateTime(2026, 4, 10));
      expect(stats[1].totalVolume, closeTo(2560, 0.001));
      expect(stats[1].workoutCount, 1);
      expect(stats[1].hasRecord, isTrue);

      // 4/15（index 6）
      expect(stats[6].date, DateTime(2026, 4, 15));
      expect(stats[6].totalVolume, closeTo(2340, 0.001));
      expect(stats[6].workoutCount, 2);
    });

    test('予定（planned）の筋トレはグラフ集計から除外し、実績（done）のみを集計する', () {
      final workouts = [
        Workout(
          exerciseName: 'ベンチプレス',
          weight: 60,
          reps: 10,
          sets: 3, // 予定 1800 -> 集計外
          rir: 2,
          date: DateTime(2026, 4, 15, 10, 0),
          status: WorkoutStatus.planned,
        ),
        Workout(
          exerciseName: 'スクワット',
          weight: 80,
          reps: 8,
          sets: 3, // 実績 1920 -> 集計対象
          rir: 2,
          date: DateTime(2026, 4, 15, 18, 0),
          status: WorkoutStatus.done,
        ),
        Workout(
          exerciseName: 'デッドリフト',
          weight: 100,
          reps: 5,
          sets: 3, // 予定のみの日 -> 0 になる
          rir: 1,
          date: DateTime(2026, 4, 14, 9, 0),
          status: WorkoutStatus.planned,
        ),
      ];

      final stats = aggregateDailyWorkoutVolume(
        workouts: workouts,
        referenceDate: referenceDate,
        days: 7,
      );

      // 4/14 は予定のみなので 0・未実施扱い
      expect(stats[5].date, DateTime(2026, 4, 14));
      expect(stats[5].totalVolume, 0);
      expect(stats[5].workoutCount, 0);
      expect(stats[5].hasRecord, isFalse);

      // 4/15 は実績のスクワットのみ集計される
      expect(stats[6].date, DateTime(2026, 4, 15));
      expect(stats[6].totalVolume, closeTo(1920, 0.001));
      expect(stats[6].workoutCount, 1);
      expect(stats[6].hasRecord, isTrue);
    });
  });

  group('buildWeightTrend', () {
    test('手入力履歴にHealth Connectの最新値を末尾へ含め、変化量を算出する', () {
      final manual = [
        WeightRecord(
          weightKg: 68.5,
          bodyFatPercent: 19.0,
          recordedAt: DateTime(2026, 4, 10, 8, 0),
          source: WeightSource.manual,
        ),
        WeightRecord(
          weightKg: 68.0,
          bodyFatPercent: 18.6,
          recordedAt: DateTime(2026, 4, 13, 8, 0),
          source: WeightSource.manual,
        ),
        // 7日範囲外（4/1）は7日集計では除外される
        WeightRecord(
          weightKg: 70.0,
          recordedAt: DateTime(2026, 4, 1, 8, 0),
          source: WeightSource.manual,
        ),
      ];

      final healthLatest = WeightRecord(
        weightKg: 67.4,
        bodyFatPercent: 18.2,
        recordedAt: DateTime(2026, 4, 15, 7, 30),
        source: WeightSource.healthConnect,
      );

      final trend = buildWeightTrend(
        manualRecords: manual,
        latestHealthWeight: healthLatest,
        referenceDate: referenceDate,
        days: 7,
      );

      expect(trend.hasData, isTrue);
      expect(trend.points.length, 3);
      expect(trend.points.first.weightKg, closeTo(68.5, 0.001));
      expect(trend.points.last.weightKg, closeTo(67.4, 0.001));
      expect(trend.points.last.source, WeightSource.healthConnect);
      expect(trend.weightChangeKg, closeTo(-1.1, 0.001));
      expect(trend.latestBodyFatPercent, closeTo(18.2, 0.001));
      expect(trend.bodyFatChangePercent, closeTo(-0.8, 0.001));
    });

    test('同日に複数記録がある場合は記録日時が新しい方を採用し、同時刻なら手入力を優先する', () {
      final manual = [
        WeightRecord(
          weightKg: 68.2,
          recordedAt: DateTime(2026, 4, 14, 7, 0),
          source: WeightSource.manual,
        ),
        WeightRecord(
          weightKg: 67.8,
          recordedAt: DateTime(2026, 4, 14, 21, 0),
          source: WeightSource.manual,
        ),
        WeightRecord(
          weightKg: 67.5,
          recordedAt: DateTime(2026, 4, 15, 8, 0),
          source: WeightSource.manual,
        ),
      ];

      final sameTimestampHealth = WeightRecord(
        weightKg: 67.9,
        recordedAt: DateTime(2026, 4, 15, 8, 0),
        source: WeightSource.healthConnect,
      );

      final trend = buildWeightTrend(
        manualRecords: manual,
        latestHealthWeight: sameTimestampHealth,
        referenceDate: referenceDate,
        days: 7,
      );

      expect(trend.points.length, 2);
      expect(trend.points[0].weightKg, closeTo(67.8, 0.001));
      expect(trend.points[1].weightKg, closeTo(67.5, 0.001));
      expect(trend.points[1].source, WeightSource.manual);
    });

    test('記録が1件のみのときは最新値が取れ、期間内変化量はnullになる', () {
      final trend = buildWeightTrend(
        manualRecords: const [],
        latestHealthWeight: WeightRecord(
          weightKg: 66.2,
          recordedAt: DateTime(2026, 4, 15, 7, 0),
          source: WeightSource.healthConnect,
        ),
        referenceDate: referenceDate,
        days: 7,
      );

      expect(trend.hasData, isTrue);
      expect(trend.latest?.weightKg, closeTo(66.2, 0.001));
      expect(trend.weightChangeKg, isNull);
      expect(trend.bodyFatChangePercent, isNull);
    });

    test('期間内に記録がないときは空になる', () {
      final trend = buildWeightTrend(
        manualRecords: [
          WeightRecord(
            weightKg: 70.0,
            recordedAt: DateTime(2026, 3, 1, 8, 0),
            source: WeightSource.manual,
          ),
        ],
        latestHealthWeight: null,
        referenceDate: referenceDate,
        days: 7,
      );

      expect(trend.hasData, isFalse);
      expect(trend.latest, isNull);
      expect(trend.weightChangeKg, isNull);
    });
  });

  group('calculatePeriodAverages', () {
    test('記録がある日を対象にカロリー・タンパク質・ボリュームの平均を算出する', () {
      final dailyNutrition = [
        DailyNutritionStat(date: DateTime(2026, 4, 13)),
        DailyNutritionStat(
          date: DateTime(2026, 4, 14),
          calories: 1800,
          protein: 90,
          fat: 50,
          carbs: 210,
        ),
        DailyNutritionStat(
          date: DateTime(2026, 4, 15),
          calories: 2200,
          protein: 110,
          fat: 60,
          carbs: 250,
        ),
      ];

      final dailyWorkouts = [
        DailyWorkoutStat(date: DateTime(2026, 4, 13)),
        DailyWorkoutStat(
          date: DateTime(2026, 4, 14),
          totalVolume: 3000,
          workoutCount: 2,
        ),
        DailyWorkoutStat(
          date: DateTime(2026, 4, 15),
          totalVolume: 5000,
          workoutCount: 3,
        ),
      ];

      final avg = calculatePeriodAverages(
        dailyNutrition: dailyNutrition,
        dailyWorkouts: dailyWorkouts,
      );

      expect(avg.recordedMealDays, 2);
      expect(avg.averageCalories, closeTo(2000, 0.001));
      expect(avg.averageProtein, closeTo(100, 0.001));
      expect(avg.averageFat, closeTo(55, 0.001));
      expect(avg.averageCarbs, closeTo(230, 0.001));

      expect(avg.recordedWorkoutDays, 2);
      expect(avg.totalWorkoutVolume, closeTo(8000, 0.001));
      expect(avg.averageWorkoutVolume, closeTo(4000, 0.001));
    });

    test('記録が0日のときもゼロ除算せず0を返す', () {
      final avg = calculatePeriodAverages(
        dailyNutrition: [
          DailyNutritionStat(date: DateTime(2026, 4, 15)),
        ],
        dailyWorkouts: [
          DailyWorkoutStat(date: DateTime(2026, 4, 15)),
        ],
      );

      expect(avg.recordedMealDays, 0);
      expect(avg.recordedWorkoutDays, 0);
      expect(avg.averageCalories, 0);
      expect(avg.averageProtein, 0);
      expect(avg.averageWorkoutVolume, 0);
      expect(avg.totalWorkoutVolume, 0);
    });
  });
}

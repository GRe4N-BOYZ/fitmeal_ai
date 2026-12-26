import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/models/weight_record.dart';
import 'package:fitmeal_ai/models/workout.dart';
import 'package:fitmeal_ai/models/workout_preset.dart';
import 'package:fitmeal_ai/services/workout_calorie_estimator.dart';

void main() {
  group('resolveBodyWeightForEstimation', () {
    test('体重記録が無い場合は 65kg 仮定（isAssumed = true）を返す', () {
      final resolved = resolveBodyWeightForEstimation();
      expect(resolved.weightKg, defaultAssumedBodyWeightKg);
      expect(resolved.isAssumed, isTrue);
      expect(resolved.source, isNull);
      expect(resolved.noteLabel, '体重65kg仮定');
    });

    test('手入力と Health Connect のうち最新の体重を採用し、出典ラベルを返す', () {
      final manual = WeightRecord(
        weightKg: 70.2,
        recordedAt: DateTime(2026, 4, 14, 8, 0),
        source: WeightSource.manual,
      );
      final health = WeightRecord(
        weightKg: 69.5,
        recordedAt: DateTime(2026, 4, 15, 7, 30),
        source: WeightSource.healthConnect,
      );

      final resolved = resolveBodyWeightForEstimation(
        manualRecords: [manual],
        healthRecords: [health],
      );
      expect(resolved.weightKg, 69.5);
      expect(resolved.isAssumed, isFalse);
      expect(resolved.source, WeightSource.healthConnect);
      expect(resolved.noteLabel, '体重69.5kg（自動）');
    });
  });

  group('消費カロリー推定（METs × 体重 × 時間 × 1.05）', () {
    test('種目ごとの METs と推定時間から妥当な消費カロリーを算出する', () {
      // ベンチプレス: METs=6.0, 10回×3セット -> 動作90秒 + 休憩180秒 = 270秒 = 4.5分
      // 65kg仮定: 6.0 * 65 * (4.5 / 60) * 1.05 = 30.7125 kcal
      final bench = Workout(
        exerciseName: 'ベンチプレス',
        weight: 60,
        reps: 10,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 15, 18, 0),
      );
      final benchEst = estimateWorkoutCalories(bench);
      expect(benchEst.mets, 6.0);
      expect(benchEst.durationMinutes, closeTo(4.5, 1e-9));
      expect(benchEst.calories, closeTo(30.7125, 1e-4));
      expect(benchEst.bodyWeight.isAssumed, isTrue);

      // アブローラー（自重）: METs=5.0, 10回×3セット -> 動作90秒 + 休憩120秒 = 210秒 = 3.5分
      // 体重70kg: 5.0 * 70 * (3.5 / 60) * 1.05 = 21.4375 kcal
      final abRoller = Workout(
        exerciseName: 'アブローラー',
        weight: 0,
        reps: 10,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 15, 18, 10),
        isBodyweight: true,
      );
      final abEst = estimateWorkoutCalories(
        abRoller,
        bodyWeight: const ResolvedBodyWeight(
          weightKg: 70.0,
          isAssumed: false,
          source: WeightSource.manual,
        ),
      );
      expect(abEst.mets, 5.0);
      expect(abEst.durationMinutes, closeTo(3.5, 1e-9));
      expect(abEst.calories, closeTo(21.4375, 1e-4));
      expect(abEst.bodyWeight.isAssumed, isFalse);
    });

    test('日次集計では実績（done）のみ合算し、予定（planned）は含めない', () {
      final date = DateTime(2026, 4, 15, 18, 0);
      final doneWorkout = Workout(
        exerciseName: 'ベンチプレス',
        weight: 60,
        reps: 10,
        sets: 3,
        rir: 2,
        date: date,
      );
      final plannedWorkout = Workout(
        exerciseName: 'スクワット',
        weight: 80,
        reps: 10,
        sets: 3,
        rir: 2,
        date: date,
        status: WorkoutStatus.planned,
      );

      final summary = estimateDailyWorkoutCalories([
        doneWorkout,
        plannedWorkout,
      ]);
      expect(summary.doneWorkoutCount, 1);
      expect(summary.hasEstimate, isTrue);
      expect(summary.totalCalories, closeTo(30.7125, 1e-4));
    });

    test('resolveDailyBurnedCalories が Health Connect 有無に応じて適切に連携する', () {
      final workoutSummary = estimateDailyWorkoutCalories([
        Workout(
          exerciseName: 'ベンチプレス',
          weight: 60,
          reps: 10,
          sets: 3,
          rir: 2,
          date: DateTime(2026, 4, 15, 18, 0),
        ),
      ]);

      // Health Connect 未連携 + 筋トレ実績あり -> 筋トレ推定値を「推定のみ」として返す
      final estimatedOnly = resolveDailyBurnedCalories(
        healthBurnedCalories: null,
        workoutEstimate: workoutSummary,
      );
      expect(estimatedOnly.hasBurnedCalories, isTrue);
      expect(estimatedOnly.isEstimatedOnly, isTrue);
      expect(estimatedOnly.displayBurnedCalories, closeTo(30.7125, 1e-4));

      // Health Connect 連携済み + 筋トレ実績あり -> 二重計上せず実測値を主値とし、筋トレ推定を内訳に保持
      final withHealth = resolveDailyBurnedCalories(
        healthBurnedCalories: 2000,
        workoutEstimate: workoutSummary,
      );
      expect(withHealth.hasBurnedCalories, isTrue);
      expect(withHealth.isEstimatedOnly, isFalse);
      expect(withHealth.displayBurnedCalories, 2000);
      expect(withHealth.workoutEstimatedCalories, closeTo(30.7125, 1e-4));

      // どちらも無し -> null（未連携）
      final none = resolveDailyBurnedCalories(
        healthBurnedCalories: null,
        workoutEstimate: estimateDailyWorkoutCalories(const []),
      );
      expect(none.hasBurnedCalories, isFalse);
      expect(none.displayBurnedCalories, isNull);
    });

    test('有酸素運動は入力時間（分）と METs・体重から消費カロリーを推定し、日次集計へ合算される', () {
      // ランニング: METs=8.3, 30分, 65kg仮定 -> 8.3 * 65 * 0.5 * 1.05 = 283.2375 kcal
      final run = Workout(
        exerciseName: 'ランニング',
        date: DateTime(2026, 4, 15, 7, 30),
        isCardio: true,
        durationMinutes: 30,
        distanceKm: 5.0,
      );
      final runEst = estimateWorkoutCalories(run);
      expect(runEst.mets, 8.3);
      expect(runEst.durationMinutes, 30.0);
      expect(runEst.calories, closeTo(283.2375, 1e-4));

      // 散歩: METs=3.0, 40分, 体重70kg -> 3.0 * 70 * (40/60) * 1.05 = 147.0 kcal
      final walk = Workout(
        exerciseName: '散歩',
        date: DateTime(2026, 4, 15, 19, 0),
        isCardio: true,
        durationMinutes: 40,
      );
      final walkEst = estimateWorkoutCalories(
        walk,
        bodyWeight: const ResolvedBodyWeight(
          weightKg: 70.0,
          isAssumed: false,
          source: WeightSource.manual,
        ),
      );
      expect(walkEst.mets, 3.0);
      expect(walkEst.durationMinutes, 40.0);
      expect(walkEst.calories, closeTo(147.0, 1e-4));

      // 有酸素のみの日次サマリーは sourceCategoryLabel = '有酸素'
      final cardioOnly = estimateDailyWorkoutCalories([run]);
      expect(cardioOnly.hasCardio, isTrue);
      expect(cardioOnly.hasStrength, isFalse);
      expect(cardioOnly.sourceCategoryLabel, '有酸素');

      // 筋トレ＋有酸素の混在日は sourceCategoryLabel = '運動' かつ両方の合計になる
      final bench = Workout(
        exerciseName: 'ベンチプレス',
        weight: 60,
        reps: 10,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 15, 18, 0),
      );
      final mixed = estimateDailyWorkoutCalories([run, bench]);
      expect(mixed.doneWorkoutCount, 2);
      expect(mixed.hasCardio, isTrue);
      expect(mixed.hasStrength, isTrue);
      expect(mixed.sourceCategoryLabel, '運動');
      expect(mixed.totalCalories, closeTo(283.2375 + 30.7125, 1e-4));
    });
  });
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/models/workout.dart';
import 'package:fitmeal_ai/models/workout_preset.dart';

void main() {
  group('種目プリセット', () {
    test('6部位すべてに定番種目が定義されており、合計20種目前後である', () {
      expect(workoutExercisePresets.length, inInclusiveRange(18, 25));

      for (final part in ExerciseBodyPart.values) {
        final presets = presetsForBodyPart(part);
        expect(presets, isNotEmpty, reason: '${part.label} に種目が定義されていること');
      }

      final names = workoutExercisePresets.map((p) => p.name).toSet();
      expect(names, containsAll([
        'ベンチプレス',
        'スクワット',
        'デッドリフト',
        '懸垂',
        'ショルダープレス',
      ]));
      // 種目名が重複していないこと
      expect(names.length, workoutExercisePresets.length);
    });

    test('searchExercisePresets で種目名・ひらがなキーワード・部位名から検索できる', () {
      expect(
        searchExercisePresets('ベンチ').map((p) => p.name),
        contains('ベンチプレス'),
      );
      expect(
        searchExercisePresets('けんすい').map((p) => p.name),
        contains('懸垂'),
      );
      expect(
        searchExercisePresets('胸').map((p) => p.name),
        contains('ベンチプレス'),
      );
      expect(searchExercisePresets('   '), isEmpty);
    });
  });

  group('Workout モデルと集計・検索純粋関数', () {
    test('既存の toMap / fromMap の保存形式を壊さず往復できる', () {
      final original = Workout(
        exerciseName: 'ベンチプレス',
        weight: 62.5,
        reps: 8,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 15, 18, 30),
      );

      final map = original.toMap();
      expect(map.keys.toSet(), {
        'exerciseName',
        'weight',
        'reps',
        'sets',
        'rir',
        'date',
      });

      final restored = Workout.fromMap(
        jsonDecode(jsonEncode(map)) as Map<String, dynamic>,
      );
      expect(restored.exerciseName, 'ベンチプレス');
      expect(restored.weight, 62.5);
      expect(restored.reps, 8);
      expect(restored.sets, 3);
      expect(restored.rir, 2);
      expect(restored.date, DateTime(2026, 4, 15, 18, 30));
      expect(restored.volume, closeTo(1500.0, 1e-9));
    });

    test('filterWorkoutsByDate と calculateTotalVolume が対象日だけを集計する', () {
      final workouts = [
        Workout(
          exerciseName: 'ベンチプレス',
          weight: 60,
          reps: 8,
          sets: 3,
          rir: 2,
          date: DateTime(2026, 4, 15, 18, 0),
        ), // 1440
        Workout(
          exerciseName: 'スクワット',
          weight: 80,
          reps: 10,
          sets: 3,
          rir: 2,
          date: DateTime(2026, 4, 15, 18, 30),
        ), // 2400
        Workout(
          exerciseName: 'デッドリフト',
          weight: 100,
          reps: 5,
          sets: 3,
          rir: 1,
          date: DateTime(2026, 4, 14, 19, 0),
        ), // 前日
      ];

      final todayList = filterWorkoutsByDate(workouts, DateTime(2026, 4, 15));
      expect(todayList.length, 2);
      expect(calculateTotalVolume(todayList), closeTo(3840.0, 1e-9));
    });

    test('findLatestWorkoutByExercise は最新日時の記録を返し、同一日時なら後方優先', () {
      final oldBench = Workout(
        exerciseName: 'ベンチプレス',
        weight: 55,
        reps: 8,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 10, 18, 0),
      );
      final latestBench = Workout(
        exerciseName: 'ベンチプレス',
        weight: 60,
        reps: 8,
        sets: 3,
        rir: 1,
        date: DateTime(2026, 4, 14, 18, 0),
      );
      final sameTimeBench = Workout(
        exerciseName: 'ベンチプレス',
        weight: 62.5,
        reps: 8,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 14, 18, 0),
      );
      final squat = Workout(
        exerciseName: 'スクワット',
        weight: 80,
        reps: 10,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 15, 18, 0),
      );

      final history = [oldBench, latestBench, sameTimeBench, squat];

      final latest = findLatestWorkoutByExercise(history, 'ベンチプレス');
      expect(latest?.weight, 62.5);

      // exclude で編集中の記録自身を除くと直前の記録が返る
      final excludingLatest = findLatestWorkoutByExercise(
        history,
        'ベンチプレス',
        exclude: sameTimeBench,
      );
      expect(excludingLatest?.weight, 60);

      // 記録のない種目は null
      expect(findLatestWorkoutByExercise(history, 'サイドレイズ'), isNull);
    });

    test('findPreviousWorkoutFor は対象記録より前の同種目最新記録だけを返す', () {
      final day1 = Workout(
        exerciseName: 'ベンチプレス',
        weight: 55,
        reps: 8,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 10, 18, 0),
      );
      final day2 = Workout(
        exerciseName: 'ベンチプレス',
        weight: 60,
        reps: 8,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 13, 18, 0),
      );
      final day3 = Workout(
        exerciseName: 'ベンチプレス',
        weight: 62.5,
        reps: 8,
        sets: 3,
        rir: 1,
        date: DateTime(2026, 4, 15, 18, 0),
      );

      final all = [day1, day2, day3];

      expect(findPreviousWorkoutFor(all, day1, targetIndex: 0), isNull);
      expect(findPreviousWorkoutFor(all, day2, targetIndex: 1)?.weight, 55);
      expect(findPreviousWorkoutFor(all, day3, targetIndex: 2)?.weight, 60);
    });

    test('extractRecentUniqueWorkouts は新しい順に重複除去して最大件数まで返す', () {
      final base = DateTime(2026, 4, 10, 18, 0);
      final history = [
        Workout(
          exerciseName: 'ベンチプレス',
          weight: 55,
          reps: 8,
          sets: 3,
          rir: 2,
          date: base,
        ),
        Workout(
          exerciseName: 'スクワット',
          weight: 80,
          reps: 8,
          sets: 3,
          rir: 2,
          date: base.add(const Duration(days: 1)),
        ),
        Workout(
          exerciseName: 'ベンチプレス',
          weight: 60,
          reps: 8,
          sets: 3,
          rir: 1,
          date: base.add(const Duration(days: 2)),
        ),
      ];

      final recent = extractRecentUniqueWorkouts(history);
      expect(recent.map((w) => w.exerciseName).toList(), ['ベンチプレス', 'スクワット']);
      expect(recent.first.weight, 60);
    });
  });

  group('予定／実績の分離とギャップ・達成率の純粋関数', () {
    test('status キーのない旧データは実績（done）として復元される', () {
      final legacyMap = <String, dynamic>{
        'exerciseName': 'ベンチプレス',
        'weight': 60,
        'reps': 8,
        'sets': 3,
        'rir': 2,
        'date': DateTime(2026, 4, 15, 18, 0).toIso8601String(),
      };

      final restored = Workout.fromMap(legacyMap);
      expect(restored.status, WorkoutStatus.done);
      expect(restored.isDone, isTrue);
      expect(restored.isPlanned, isFalse);
      expect(restored.hasPlan, isFalse);
      expect(restored.plannedVolume, isNull);
      expect(restored.actualVolume, closeTo(1440.0, 1e-9));
      expect(restored.volumeGap, isNull);
    });

    test('予定（planned）と予定由来の実績（done）が toMap / fromMap で往復できる', () {
      final planned = Workout(
        exerciseName: 'ベンチプレス',
        weight: 60,
        reps: 10,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 15, 10, 0),
        status: WorkoutStatus.planned,
      );

      final restoredPlanned = Workout.fromMap(
        jsonDecode(jsonEncode(planned.toMap())) as Map<String, dynamic>,
      );
      expect(restoredPlanned.status, WorkoutStatus.planned);
      expect(restoredPlanned.isPlanned, isTrue);
      expect(restoredPlanned.plannedVolume, closeTo(1800.0, 1e-9));
      expect(restoredPlanned.actualVolume, 0.0);
      expect(restoredPlanned.volumeGap, closeTo(-1800.0, 1e-9));

      // 予定から実績へ完了し、元の予定値が保持されること
      final completed = restoredPlanned.completeAsActual(
        weight: 60,
        reps: 8,
        sets: 3,
        rir: 1,
      );
      final restoredCompleted = Workout.fromMap(
        jsonDecode(jsonEncode(completed.toMap())) as Map<String, dynamic>,
      );
      expect(restoredCompleted.status, WorkoutStatus.done);
      expect(restoredCompleted.hasPlan, isTrue);
      expect(restoredCompleted.plannedWeight, 60);
      expect(restoredCompleted.plannedReps, 10);
      expect(restoredCompleted.plannedSets, 3);
      expect(restoredCompleted.plannedRir, 2);
      expect(restoredCompleted.plannedVolume, closeTo(1800.0, 1e-9));
      expect(restoredCompleted.actualVolume, closeTo(1440.0, 1e-9));
      expect(restoredCompleted.volumeGap, closeTo(-360.0, 1e-9));
    });

    test('calculateWorkoutVolumeGap が予定あり（未実施・未達・達成・超過）と予定なしを正しく算出する', () {
      final date = DateTime(2026, 4, 15, 18, 0);
      final directDone = Workout(
        exerciseName: 'ベンチプレス',
        weight: 60,
        reps: 8,
        sets: 3,
        rir: 2,
        date: date,
      );
      final pendingPlan = Workout(
        exerciseName: 'ベンチプレス',
        weight: 60,
        reps: 10,
        sets: 3,
        rir: 2,
        date: date,
        status: WorkoutStatus.planned,
      ); // planned=1800
      final underAchieved = pendingPlan.completeAsActual(
        weight: 60,
        reps: 8,
        sets: 3,
        rir: 1,
      ); // actual=1440 -> -360
      final exactAchieved = pendingPlan.completeAsActual(
        weight: 60,
        reps: 10,
        sets: 3,
        rir: 2,
      ); // actual=1800 -> 0
      final overAchieved = pendingPlan.completeAsActual(
        weight: 65,
        reps: 10,
        sets: 3,
        rir: 1,
      ); // actual=1950 -> +150

      expect(calculateWorkoutVolumeGap(directDone), isNull);
      expect(calculateWorkoutVolumeGap(pendingPlan), closeTo(-1800.0, 1e-9));
      expect(calculateWorkoutVolumeGap(underAchieved), closeTo(-360.0, 1e-9));
      expect(calculateWorkoutVolumeGap(exactAchieved), closeTo(0.0, 1e-9));
      expect(calculateWorkoutVolumeGap(overAchieved), closeTo(150.0, 1e-9));
    });

    test('calculateAchievementRate が達成率を計算し、予定ボリューム0以下でゼロ除算せず null を返す', () {
      expect(
        calculateAchievementRate(actualVolume: 0, plannedVolume: 0),
        isNull,
      );
      expect(
        calculateAchievementRate(actualVolume: 500, plannedVolume: 0),
        isNull,
      );
      expect(
        calculateAchievementRate(actualVolume: 0, plannedVolume: 2000),
        closeTo(0.0, 1e-9),
      );
      expect(
        calculateAchievementRate(actualVolume: 1500, plannedVolume: 2000),
        closeTo(0.75, 1e-9),
      );
      expect(
        calculateAchievementRate(actualVolume: 2000, plannedVolume: 2000),
        closeTo(1.0, 1e-9),
      );
      expect(
        calculateAchievementRate(actualVolume: 2400, plannedVolume: 2000),
        closeTo(1.2, 1e-9),
      );
    });

    test('calculateDailyWorkoutProgress が予定・実績混在日のボリューム差と達成率を正しく集計する', () {
      final date = DateTime(2026, 4, 15, 18, 0);
      final plannedBenchDone = Workout(
        exerciseName: 'ベンチプレス',
        weight: 60,
        reps: 10,
        sets: 3,
        rir: 2,
        date: date,
        status: WorkoutStatus.planned,
      ).completeAsActual(
        weight: 60,
        reps: 8,
        sets: 3,
        rir: 1,
      ); // planned=1800, actual=1440
      final plannedSquatPending = Workout(
        exerciseName: 'スクワット',
        weight: 80,
        reps: 10,
        sets: 3,
        rir: 2,
        date: date,
        status: WorkoutStatus.planned,
      ); // planned=2400, actual=0
      final extraDone = Workout(
        exerciseName: 'サイドレイズ',
        weight: 10,
        reps: 12,
        sets: 3,
        rir: 2,
        date: date,
      ); // planned=null, actual=360

      final dayWorkouts = [plannedBenchDone, plannedSquatPending, extraDone];
      final progress = calculateDailyWorkoutProgress(dayWorkouts);

      expect(progress.hasPlan, isTrue);
      expect(progress.plannedCount, 2);
      expect(progress.remainingPlannedCount, 1);
      expect(progress.doneCount, 2);
      expect(progress.doneSets, 6);
      expect(progress.plannedVolume, closeTo(4200.0, 1e-9));
      expect(progress.actualVolume, closeTo(1800.0, 1e-9));
      expect(progress.volumeGap, closeTo(-2400.0, 1e-9));
      expect(progress.achievementRate, closeTo(1800.0 / 4200.0, 1e-9));
      expect(progress.achievementPercent, 43);

      // calculateTotalVolume も予定を含めず実績合計のみを返す
      expect(calculateTotalVolume(dayWorkouts), closeTo(1800.0, 1e-9));
      expect(calculatePlannedVolume(dayWorkouts), closeTo(4200.0, 1e-9));
    });

    test('予定（planned）は前回記録検索や最近やった種目一覧に混ざらない', () {
      final doneBench = Workout(
        exerciseName: 'ベンチプレス',
        weight: 60,
        reps: 8,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 14, 18, 0),
      );
      final plannedBench = Workout(
        exerciseName: 'ベンチプレス',
        weight: 70,
        reps: 8,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 15, 10, 0),
        status: WorkoutStatus.planned,
      );
      final plannedOnlySquat = Workout(
        exerciseName: 'スクワット',
        weight: 90,
        reps: 8,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 15, 10, 5),
        status: WorkoutStatus.planned,
      );

      final history = [doneBench, plannedBench, plannedOnlySquat];

      expect(findLatestWorkoutByExercise(history, 'ベンチプレス')?.weight, 60);
      expect(findLatestWorkoutByExercise(history, 'スクワット'), isNull);
      expect(
        extractRecentUniqueWorkouts(history).map((w) => w.exerciseName).toList(),
        ['ベンチプレス'],
      );
    });

    test('formatSignedWorkoutNumber が正負とゼロを整形する', () {
      expect(formatSignedWorkoutNumber(150), '+150');
      expect(formatSignedWorkoutNumber(-360), '-360');
      expect(formatSignedWorkoutNumber(12.5), '+12.5');
      expect(formatSignedWorkoutNumber(0), '±0');
    });
  });
}

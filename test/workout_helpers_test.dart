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
}

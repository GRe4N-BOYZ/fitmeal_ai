import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/models/pet.dart';
import 'package:fitmeal_ai/models/workout.dart';
import 'package:fitmeal_ai/screens/home/home_screen.dart';
import 'package:fitmeal_ai/services/pet_growth.dart';
import 'package:fitmeal_ai/services/pet_storage.dart';

Meal _makeMeal({
  required String foodName,
  required DateTime date,
  required double proteinPer100g,
  required double fatPer100g,
  required double carbsPer100g,
  double quantity = 100,
}) {
  final caloriesPer100g =
      proteinPer100g * 4 + fatPer100g * 9 + carbsPer100g * 4;
  return Meal(
    type: '昼食',
    foodName: foodName,
    quantity: quantity,
    date: date,
    caloriesPer100g: caloriesPer100g,
    proteinPer100g: proteinPer100g,
    fatPer100g: fatPer100g,
    carbsPer100g: carbsPer100g,
  );
}

void main() {
  group('PetState モデル', () {
    test('toMap / fromMap で JSON 往復できる（lastRecordDate あり）', () {
      final recordedDate = DateTime(2026, 4, 15);
      final state = PetState(
        level: 4,
        exp: 65,
        muscle: 12.5,
        stamina: 8.2,
        balance: 9.7,
        streakDays: 5,
        lastRecordDate: recordedDate,
      );

      final encoded = jsonEncode(state.toMap());
      final restored = PetState.fromMap(
        jsonDecode(encoded) as Map<String, dynamic>,
      );

      expect(restored.level, 4);
      expect(restored.exp, 65);
      expect(restored.muscle, 12.5);
      expect(restored.stamina, 8.2);
      expect(restored.balance, 9.7);
      expect(restored.streakDays, 5);
      expect(restored.lastRecordDate, recordedDate);
      expect(restored.growthType, GrowthType.muscle);
    });

    test('toMap / fromMap で JSON 往復できる（lastRecordDate が null）', () {
      const state = PetState();
      final encoded = jsonEncode(state.toMap());
      final restored = PetState.fromMap(
        jsonDecode(encoded) as Map<String, dynamic>,
      );

      expect(restored.level, 1);
      expect(restored.exp, 0);
      expect(restored.muscle, PetState.initialParameter);
      expect(restored.stamina, PetState.initialParameter);
      expect(restored.balance, PetState.initialParameter);
      expect(restored.streakDays, 0);
      expect(restored.lastRecordDate, isNull);
      expect(restored.growthType, GrowthType.balance);
    });

    test('成長タイプは最大パラメータから導出され、同点ならバランス型を優先する', () {
      const musclePet = PetState(muscle: 10, stamina: 5, balance: 5);
      const staminaPet = PetState(muscle: 5, stamina: 10, balance: 5);
      const balancePet = PetState(muscle: 5, stamina: 5, balance: 10);
      const muscleStaminaTie = PetState(muscle: 10, stamina: 10, balance: 5);
      const allTie = PetState(muscle: 10, stamina: 10, balance: 10);

      expect(musclePet.growthType, GrowthType.muscle);
      expect(staminaPet.growthType, GrowthType.stamina);
      expect(balancePet.growthType, GrowthType.balance);
      expect(muscleStaminaTie.growthType, GrowthType.balance);
      expect(allTie.growthType, GrowthType.balance);
    });
  });

  group('経験値加算とレベルアップ', () {
    test('expToNextLevel は線形に増加する', () {
      expect(expToNextLevel(1), 100);
      expect(expToNextLevel(2), 120);
      expect(expToNextLevel(3), 140);
    });

    test('PFCバランスが良い食事ほど獲得経験値が多くなる', () {
      final date = DateTime(2026, 4, 15, 12, 0);
      // 理想比ちょうど（P20% / F25% / C55% -> 400kcal のうち P20g, F11.11g, C55g）
      final balancedMeal = _makeMeal(
        foodName: 'バランス定食',
        date: date,
        proteinPer100g: 20.0,
        fatPer100g: 100.0 / 9.0,
        carbsPer100g: 55.0,
      );
      // タンパク質に偏った食事
      final skewedMeal = _makeMeal(
        foodName: '鶏むね肉',
        date: date,
        proteinPer100g: 23.3,
        fatPer100g: 1.9,
        carbsPer100g: 0.1,
      );

      final afterBalanced = applyMeal(const PetState(), balancedMeal);
      final afterSkewed = applyMeal(const PetState(), skewedMeal);

      expect(afterBalanced.exp, baseMealExp + maxPfcBonusExp);
      expect(afterSkewed.exp, baseMealExp);
      expect(afterBalanced.exp, greaterThan(afterSkewed.exp));
    });

    test('必要経験値に達するとレベルアップし余剰経験値が繰り越される', () {
      final meal = _makeMeal(
        foodName: 'バランス定食',
        date: DateTime(2026, 4, 15, 12, 0),
        proteinPer100g: 20.0,
        fatPer100g: 100.0 / 9.0,
        carbsPer100g: 55.0,
      );
      // Lv.1 の必要経験値は 100。現在 90 EXP + 30 EXP = 120 -> Lv.2, 残り 20 EXP
      const state = PetState(level: 1, exp: 90);
      final next = applyMeal(state, meal);

      expect(next.level, 2);
      expect(next.exp, 20);
    });

    test('経験値が複数レベル分溜まっている場合も連続でレベルアップする', () {
      final meal = _makeMeal(
        foodName: 'バランス定食',
        date: DateTime(2026, 4, 15, 12, 0),
        proteinPer100g: 20.0,
        fatPer100g: 100.0 / 9.0,
        carbsPer100g: 55.0,
      );
      // Lv.1(100) + Lv.2(120) = 220。現在 210 + 30 = 240 -> Lv.3, 残り 20 EXP
      const state = PetState(level: 1, exp: 210);
      final next = applyMeal(state, meal);

      expect(next.level, 3);
      expect(next.exp, 20);
    });
  });

  group('PFC傾向とパラメータ成長', () {
    test('高タンパクな食事は muscle が最も伸び、筋肉型になる', () {
      final chicken = _makeMeal(
        foodName: '鶏むね肉',
        date: DateTime(2026, 4, 15, 12, 0),
        proteinPer100g: 23.3,
        fatPer100g: 1.9,
        carbsPer100g: 0.1,
      );

      final next = applyMeal(const PetState(), chicken);

      expect(next.muscle, greaterThan(next.stamina));
      expect(next.muscle, greaterThan(next.balance));
      expect(next.growthType, GrowthType.muscle);
    });

    test('高炭水化物な食事は stamina が最も伸び、スタミナ型になる', () {
      final rice = _makeMeal(
        foodName: 'ごはん',
        date: DateTime(2026, 4, 15, 12, 0),
        proteinPer100g: 2.5,
        fatPer100g: 0.3,
        carbsPer100g: 37.1,
      );

      final next = applyMeal(const PetState(), rice);

      expect(next.stamina, greaterThan(next.muscle));
      expect(next.stamina, greaterThan(next.balance));
      expect(next.growthType, GrowthType.stamina);
    });

    test('PFCバランスが良い食事は balance が最も伸び、バランス型になる', () {
      final balanced = _makeMeal(
        foodName: 'バランス定食',
        date: DateTime(2026, 4, 15, 12, 0),
        proteinPer100g: 20.0,
        fatPer100g: 100.0 / 9.0,
        carbsPer100g: 55.0,
      );

      final next = applyMeal(const PetState(), balanced);

      expect(next.balance, greaterThan(next.muscle));
      expect(next.balance, greaterThan(next.stamina));
      expect(next.growthType, GrowthType.balance);
    });
  });

  group('連続記録日数の更新', () {
    Meal mealOn(DateTime date) => _makeMeal(
      foodName: 'ごはん',
      date: date,
      proteinPer100g: 2.5,
      fatPer100g: 0.3,
      carbsPer100g: 37.1,
    );

    test('初回記録で streakDays が 1 になる', () {
      final next = applyMeal(const PetState(), mealOn(DateTime(2026, 4, 15, 8)));

      expect(next.streakDays, 1);
      expect(next.lastRecordDate, DateTime(2026, 4, 15));
    });

    test('同日の追加記録では streakDays が据え置かれる', () {
      final initial = PetState(
        streakDays: 3,
        lastRecordDate: DateTime(2026, 4, 15),
      );

      final next = applyMeal(initial, mealOn(DateTime(2026, 4, 15, 19, 30)));

      expect(next.streakDays, 3);
      expect(next.lastRecordDate, DateTime(2026, 4, 15));
    });

    test('翌日の記録では streakDays が +1 される', () {
      final initial = PetState(
        streakDays: 3,
        lastRecordDate: DateTime(2026, 4, 15),
      );

      final next = applyMeal(initial, mealOn(DateTime(2026, 4, 16, 7, 30)));

      expect(next.streakDays, 4);
      expect(next.lastRecordDate, DateTime(2026, 4, 16));
    });

    test('2日以上空いた場合は streakDays が 1 に戻る', () {
      final initial = PetState(
        streakDays: 5,
        lastRecordDate: DateTime(2026, 4, 15),
      );

      final next = applyMeal(initial, mealOn(DateTime(2026, 4, 17, 12, 0)));

      expect(next.streakDays, 1);
      expect(next.lastRecordDate, DateTime(2026, 4, 17));
    });

    test('過去日の食事を後から記録しても最新の連続記録と最終記録日は巻き戻らない', () {
      final initial = PetState(
        streakDays: 4,
        lastRecordDate: DateTime(2026, 4, 15),
      );

      final next = applyMeal(initial, mealOn(DateTime(2026, 4, 13, 12, 0)));

      expect(next.streakDays, 4);
      expect(next.lastRecordDate, DateTime(2026, 4, 15));
    });
  });

  group('衰退ロジック（applyDecay）', () {
    test('未記録・当日・翌日はパラメータが減少しない', () {
      const empty = PetState(muscle: 10, stamina: 10, balance: 10);
      expect(applyDecay(empty, DateTime(2026, 4, 20)).muscle, 10);

      final state = PetState(
        level: 3,
        exp: 40,
        muscle: 10,
        stamina: 8,
        balance: 6,
        lastRecordDate: DateTime(2026, 4, 15),
      );

      final sameDay = applyDecay(state, DateTime(2026, 4, 15));
      final nextDay = applyDecay(state, DateTime(2026, 4, 16));

      expect(sameDay.muscle, 10);
      expect(nextDay.muscle, 10);
    });

    test('2日以上空くと空いた日数に応じて減少し、レベルと経験値は下がらない', () {
      final state = PetState(
        level: 5,
        exp: 80,
        muscle: 10.0,
        stamina: 8.0,
        balance: 6.0,
        lastRecordDate: DateTime(2026, 4, 15),
      );

      // 4/15 -> 4/19 は経過4日 = 空き3日 -> 減少量 3 * 0.5 = 1.5
      final decayed = applyDecay(state, DateTime(2026, 4, 19));

      expect(decayed.muscle, closeTo(8.5, 1e-9));
      expect(decayed.stamina, closeTo(6.5, 1e-9));
      expect(decayed.balance, closeTo(4.5, 1e-9));
      expect(decayed.level, 5);
      expect(decayed.exp, 80);
    });

    test('長期間空いてもパラメータは下限（1.0）で止まりゼロ以下にならない', () {
      final state = PetState(
        level: 7,
        exp: 95,
        muscle: 10.0,
        stamina: 3.0,
        balance: 1.5,
        lastRecordDate: DateTime(2026, 1, 1),
      );

      final decayed = applyDecay(state, DateTime(2026, 12, 31));

      expect(decayed.muscle, minParameterAfterDecay);
      expect(decayed.stamina, minParameterAfterDecay);
      expect(decayed.balance, minParameterAfterDecay);
      expect(decayed.muscle, greaterThan(0));
      expect(decayed.stamina, greaterThan(0));
      expect(decayed.balance, greaterThan(0));
      expect(decayed.level, 7);
      expect(decayed.exp, 95);
    });
  });

  group('PetStorage と HomeScreen 連携', () {
    test('未保存時は初期状態を返し、保存した PetState を読み込める', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = PetStorage();

      final initial = await storage.loadPetState();
      expect(initial.level, 1);
      expect(initial.exp, 0);
      expect(initial.lastRecordDate, isNull);

      final saved = PetState(
        level: 3,
        exp: 45,
        muscle: 14.0,
        stamina: 6.0,
        balance: 7.0,
        streakDays: 2,
        lastRecordDate: DateTime(2026, 4, 15),
      );
      await storage.savePetState(saved);

      final loaded = await storage.loadPetState();
      expect(loaded.level, 3);
      expect(loaded.exp, 45);
      expect(loaded.muscle, 14.0);
      expect(loaded.growthType, GrowthType.muscle);
      expect(loaded.streakDays, 2);
      expect(loaded.lastRecordDate, DateTime(2026, 4, 15));
    });

    testWidgets('HomeScreen にレベル・経験値進捗・成長タイプが表示される', (
      WidgetTester tester,
    ) async {
      final saved = PetState(
        level: 2,
        exp: 60,
        muscle: 12.0,
        stamina: 5.0,
        balance: 4.0,
        streakDays: 2,
        lastRecordDate: DateTime(2026, 4, 15),
      );
      SharedPreferences.setMockInitialValues({
        'pet_state': jsonEncode(saved.toMap()),
      });

      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(initialDate: DateTime(2026, 4, 15)),
        ),
      );
      // PetCharacter の常時待機アニメーションがあるため pump で初期ロード完了を描画する
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Lv.2'), findsOneWidget);
      expect(find.text('成長タイプ：筋肉型'), findsOneWidget);
      expect(find.text('EXP 60 / 120'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('HomeScreen 表示時に空いた日数分の衰退が反映される', (
      WidgetTester tester,
    ) async {
      // 4/15 時点では筋肉がわずかに最大（筋肉型）だが、長期間空くと全パラメータが下限1.0で同点になりバランス型へ戻る
      final saved = PetState(
        level: 3,
        exp: 40,
        muscle: 3.0,
        stamina: 2.0,
        balance: 2.0,
        streakDays: 2,
        lastRecordDate: DateTime(2026, 4, 15),
      );
      SharedPreferences.setMockInitialValues({
        'pet_state': jsonEncode(saved.toMap()),
      });

      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(initialDate: DateTime(2026, 5, 15)),
        ),
      );
      // PetCharacter の常時待機アニメーションがあるため pump で初期ロード完了を描画する
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // レベルと経験値は下がらない
      expect(find.text('Lv.3'), findsOneWidget);
      expect(find.text('EXP 40 / 140'), findsOneWidget);
      // 衰退で全パラメータが下限 1.0 に揃うためバランス型になる
      expect(find.text('成長タイプ：バランス型'), findsOneWidget);
    });
  });

  group('筋トレ育成連動（applyWorkout）', () {
    Workout makeWorkout({
      String exerciseName = 'ベンチプレス',
      required double weight,
      required int reps,
      required int sets,
      int rir = 2,
      required DateTime date,
    }) {
      return Workout(
        exerciseName: exerciseName,
        weight: weight,
        reps: reps,
        sets: sets,
        rir: rir,
        date: date,
      );
    }

    test('自重（0kg）でも基礎経験値と基礎筋肉パラメータが伸び、スタミナ・バランスは変わらない', () {
      final bodyweight = makeWorkout(
        exerciseName: '懸垂',
        weight: 0,
        reps: 10,
        sets: 3,
        date: DateTime(2026, 4, 15, 18, 0),
      );

      final next = applyWorkout(const PetState(), bodyweight);

      expect(next.exp, baseWorkoutExp);
      expect(
        next.muscle,
        closeTo(PetState.initialParameter + baseWorkoutMuscleGain, 1e-9),
      );
      expect(next.stamina, PetState.initialParameter);
      expect(next.balance, PetState.initialParameter);
      expect(next.growthType, GrowthType.muscle);
      expect(next.streakDays, 1);
      expect(next.lastRecordDate, DateTime(2026, 4, 15));
    });

    test('ボリュームが大きいほど筋肉パラメータと経験値が大きく伸び、基準以上で上限に達する', () {
      final date = DateTime(2026, 4, 15, 18, 0);
      final light = makeWorkout(weight: 20, reps: 10, sets: 2, date: date); // 400
      final medium = makeWorkout(weight: 60, reps: 8, sets: 3, date: date); // 1440
      final heavy = makeWorkout(weight: 100, reps: 10, sets: 3, date: date); // 3000 (上限超)

      final afterLight = applyWorkout(const PetState(), light);
      final afterMedium = applyWorkout(const PetState(), medium);
      final afterHeavy = applyWorkout(const PetState(), heavy);

      expect(afterMedium.muscle, greaterThan(afterLight.muscle));
      expect(afterHeavy.muscle, greaterThan(afterMedium.muscle));
      expect(afterMedium.exp, greaterThan(afterLight.exp));
      expect(afterHeavy.exp, baseWorkoutExp + maxWorkoutVolumeBonusExp);
      expect(
        afterHeavy.muscle,
        closeTo(
          PetState.initialParameter +
              baseWorkoutMuscleGain +
              maxWorkoutVolumeMuscleGain,
          1e-9,
        ),
      );
    });

    test('筋トレの経験値加算でもレベルアップと余剰経験値の繰り越しが行われる', () {
      final workout = makeWorkout(
        weight: 100,
        reps: 10,
        sets: 2, // 2000 -> 25 EXP
        date: DateTime(2026, 4, 15, 18, 0),
      );
      const state = PetState(level: 1, exp: 90);

      final next = applyWorkout(state, workout);

      expect(next.level, 2);
      expect(next.exp, 15);
    });

    test('連続記録日数は食事と共通で、筋トレだけの日も連続記録として加算される', () {
      // 1日目: 食事のみ
      final day1Meal = _makeMeal(
        foodName: 'ごはん',
        date: DateTime(2026, 4, 15, 12, 0),
        proteinPer100g: 2.5,
        fatPer100g: 0.3,
        carbsPer100g: 37.1,
      );
      final afterDay1 = applyMeal(const PetState(), day1Meal);
      expect(afterDay1.streakDays, 1);

      // 2日目: 筋トレのみ -> 連続記録が 2 日に伸びる
      final day2Workout = makeWorkout(
        weight: 60,
        reps: 8,
        sets: 3,
        date: DateTime(2026, 4, 16, 19, 0),
      );
      final afterDay2 = applyWorkout(afterDay1, day2Workout);
      expect(afterDay2.streakDays, 2);
      expect(afterDay2.lastRecordDate, DateTime(2026, 4, 16));

      // 同日の2種目目 -> 連続記録は据え置き
      final day2Second = makeWorkout(
        exerciseName: 'スクワット',
        weight: 80,
        reps: 8,
        sets: 3,
        date: DateTime(2026, 4, 16, 19, 30),
      );
      final afterDay2Second = applyWorkout(afterDay2, day2Second);
      expect(afterDay2Second.streakDays, 2);

      // 3日目: 食事のみ -> 連続記録が 3 日に伸びる
      final day3Meal = _makeMeal(
        foodName: '鶏むね肉',
        date: DateTime(2026, 4, 17, 12, 0),
        proteinPer100g: 23.3,
        fatPer100g: 1.9,
        carbsPer100g: 0.1,
      );
      final afterDay3 = applyMeal(afterDay2Second, day3Meal);
      expect(afterDay3.streakDays, 3);
      expect(afterDay3.lastRecordDate, DateTime(2026, 4, 17));

      // 過去日の筋トレを後から追加しても連続記録は巻き戻らない
      final pastWorkout = makeWorkout(
        weight: 50,
        reps: 10,
        sets: 3,
        date: DateTime(2026, 4, 14, 18, 0),
      );
      final afterPast = applyWorkout(afterDay3, pastWorkout);
      expect(afterPast.streakDays, 3);
      expect(afterPast.lastRecordDate, DateTime(2026, 4, 17));
    });

    test('予定（planned）の筋トレでは経験値・筋肉・連続記録が変化せず、実績化すると成長する', () {
      final planned = Workout(
        exerciseName: 'ベンチプレス',
        weight: 80,
        reps: 10,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 15, 10, 0),
        status: WorkoutStatus.planned,
      );

      final afterPlan = applyWorkout(const PetState(), planned);
      expect(afterPlan.level, 1);
      expect(afterPlan.exp, 0);
      expect(afterPlan.muscle, PetState.initialParameter);
      expect(afterPlan.streakDays, 0);
      expect(afterPlan.lastRecordDate, isNull);

      final done = planned.completeAsActual(
        weight: 80,
        reps: 8,
        sets: 3,
        rir: 1,
      );
      final afterDone = applyWorkout(afterPlan, done);
      expect(afterDone.exp, greaterThan(0));
      expect(afterDone.muscle, greaterThan(PetState.initialParameter));
      expect(afterDone.streakDays, 1);
      expect(afterDone.lastRecordDate, DateTime(2026, 4, 15));
    });

    test('有酸素運動は stamina に寄与し muscle・balance は変化しない（時間に応じて上限まで伸びる）', () {
      final date = DateTime(2026, 4, 15, 7, 30);
      final shortWalk = Workout(
        exerciseName: '散歩',
        date: date,
        isCardio: true,
        durationMinutes: 15,
      );
      final mediumRun = Workout(
        exerciseName: 'ランニング',
        date: date,
        isCardio: true,
        durationMinutes: 30,
        distanceKm: 5.0,
      );
      final longBike = Workout(
        exerciseName: 'サイクリング',
        date: date,
        isCardio: true,
        durationMinutes: 90, // 上限60分超
        distanceKm: 25.0,
      );

      final afterShort = applyWorkout(const PetState(), shortWalk);
      final afterMedium = applyWorkout(const PetState(), mediumRun);
      final afterLong = applyWorkout(const PetState(), longBike);

      // すべて stamina のみが伸び、muscle / balance は初期値のまま
      expect(afterShort.stamina, greaterThan(PetState.initialParameter));
      expect(afterShort.muscle, PetState.initialParameter);
      expect(afterShort.balance, PetState.initialParameter);
      expect(afterShort.growthType, GrowthType.stamina);
      expect(afterShort.streakDays, 1);

      // 30分 -> 基礎15 + ボーナス5 = 20 EXP, 基礎1.0 + ボーナス2.0 = +3.0 stamina
      expect(afterMedium.exp, baseCardioExp + 5);
      expect(
        afterMedium.stamina,
        closeTo(PetState.initialParameter + 3.0, 1e-9),
      );
      expect(afterMedium.stamina, greaterThan(afterShort.stamina));

      // 60分以上で上限到達
      expect(afterLong.exp, baseCardioExp + maxCardioDurationBonusExp);
      expect(
        afterLong.stamina,
        closeTo(
          PetState.initialParameter +
              baseCardioStaminaGain +
              maxCardioDurationStaminaGain,
          1e-9,
        ),
      );
    });

    test('予定（planned）の有酸素運動では成長せず、実績化すると stamina が伸びる', () {
      final plannedWalk = Workout(
        exerciseName: 'ウォーキング',
        date: DateTime(2026, 4, 15, 8, 0),
        isCardio: true,
        durationMinutes: 30,
        status: WorkoutStatus.planned,
      );

      final afterPlan = applyWorkout(const PetState(), plannedWalk);
      expect(afterPlan.exp, 0);
      expect(afterPlan.stamina, PetState.initialParameter);
      expect(afterPlan.streakDays, 0);

      final doneWalk = plannedWalk.completeAsActual(durationMinutes: 30);
      final afterDone = applyWorkout(afterPlan, doneWalk);
      expect(afterDone.exp, baseCardioExp + 5);
      expect(afterDone.stamina, greaterThan(PetState.initialParameter));
      expect(afterDone.muscle, PetState.initialParameter);
      expect(afterDone.streakDays, 1);
    });
  });
}

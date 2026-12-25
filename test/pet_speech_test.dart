import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/models/pet.dart';
import 'package:fitmeal_ai/services/pet_speech.dart';

NutritionSummary _summaryFromPfc({
  required double protein,
  required double fat,
  required double carbs,
}) {
  final calories = protein * 4 + fat * 9 + carbs * 4;
  return NutritionSummary(
    calories: calories,
    protein: protein,
    fat: fat,
    carbs: carbs,
  );
}

void main() {
  group('resolvePetSpeechCategory（優先順位）', () {
    test('1. 記録が2日以上空いているときは最優先で lonely になる', () {
      final state = PetState(
        streakDays: 5,
        lastRecordDate: DateTime(2026, 4, 10),
      );
      final category = resolvePetSpeechCategory(
        petState: state,
        todaySummary: const NutritionSummary(),
        now: DateTime(2026, 4, 12, 8, 0),
      );

      expect(category, PetSpeechCategory.lonely);
    });

    test('2. 今日まだ記録がないときは時間帯で朝・昼・夜が切り替わる', () {
      final state = PetState(
        streakDays: 2,
        lastRecordDate: DateTime(2026, 4, 14),
      );

      expect(
        resolvePetSpeechCategory(
          petState: state,
          todaySummary: const NutritionSummary(),
          now: DateTime(2026, 4, 15, 7, 30),
        ),
        PetSpeechCategory.promptMorning,
      );
      expect(
        resolvePetSpeechCategory(
          petState: state,
          todaySummary: const NutritionSummary(),
          now: DateTime(2026, 4, 15, 12, 15),
        ),
        PetSpeechCategory.promptNoon,
      );
      expect(
        resolvePetSpeechCategory(
          petState: state,
          todaySummary: const NutritionSummary(),
          now: DateTime(2026, 4, 15, 20, 0),
        ),
        PetSpeechCategory.promptNight,
      );
      // 深夜（0〜4時台）も夜カテゴリ
      expect(
        resolvePetSpeechCategory(
          petState: state,
          todaySummary: const NutritionSummary(),
          now: DateTime(2026, 4, 15, 1, 0),
        ),
        PetSpeechCategory.promptNight,
      );
    });

    test('初回起動（lastRecordDate が null）で記録がないときも時間帯別の催促になる', () {
      final category = resolvePetSpeechCategory(
        petState: const PetState(),
        todaySummary: const NutritionSummary(),
        now: DateTime(2026, 4, 15, 9, 0),
      );

      expect(category, PetSpeechCategory.promptMorning);
    });

    test('3. PFCの偏りが大きいときは不足・過多のカテゴリになる', () {
      final state = PetState(
        streakDays: 3,
        lastRecordDate: DateTime(2026, 4, 15),
      );
      final now = DateTime(2026, 4, 15, 13, 0);

      // タンパク質不足（白米だけのような配分: P 7%, F 2%, C 91%）
      final lowProteinSummary = _summaryFromPfc(
        protein: 5,
        fat: 0.6,
        carbs: 70,
      );
      expect(
        resolvePetSpeechCategory(
          petState: state,
          todaySummary: lowProteinSummary,
          now: now,
        ),
        PetSpeechCategory.lowProtein,
      );

      // 脂質過多（揚げ物中心: P 16%, F 54%, C 30%）
      final highFatSummary = _summaryFromPfc(
        protein: 20,
        fat: 30,
        carbs: 38,
      );
      expect(
        resolvePetSpeechCategory(
          petState: state,
          todaySummary: highFatSummary,
          now: now,
        ),
        PetSpeechCategory.highFat,
      );

      // 炭水化物不足（鶏むね肉だけ: P 85%, F 14%, C 1%）
      final lowCarbsSummary = _summaryFromPfc(
        protein: 46,
        fat: 3.4,
        carbs: 0.5,
      );
      expect(
        resolvePetSpeechCategory(
          petState: state,
          todaySummary: lowCarbsSummary,
          now: now,
        ),
        PetSpeechCategory.lowCarbs,
      );
    });

    test('4. バランスが良いときは goodBalance になる', () {
      final state = PetState(
        streakDays: 4,
        lastRecordDate: DateTime(2026, 4, 15),
      );
      // 理想比ちょうど（P20% / F25% / C55%）
      final balanced = _summaryFromPfc(
        protein: 20,
        fat: 100 / 9,
        carbs: 55,
      );

      final category = resolvePetSpeechCategory(
        petState: state,
        todaySummary: balanced,
        now: DateTime(2026, 4, 15, 19, 0),
      );

      expect(category, PetSpeechCategory.goodBalance);
    });

    test('5. 大きな偏りがなくバランス満点でもない連続記録中は streak になる', () {
      final state = PetState(
        streakDays: 4,
        lastRecordDate: DateTime(2026, 4, 15),
      );
      // P=35%, F=25%, C=40% -> 偏りしきい値外、かつ balanceScore=0.70 (< 0.75)
      final moderate = _summaryFromPfc(
        protein: 35,
        fat: 100 / 9,
        carbs: 40,
      );

      final category = resolvePetSpeechCategory(
        petState: state,
        todaySummary: moderate,
        now: DateTime(2026, 4, 15, 19, 0),
      );

      expect(category, PetSpeechCategory.streak);
    });

    test('6. 初日記録で偏りがなく通常バランスのときは cheer になる', () {
      final state = PetState(
        streakDays: 1,
        lastRecordDate: DateTime(2026, 4, 15),
      );
      final moderate = _summaryFromPfc(
        protein: 35,
        fat: 100 / 9,
        carbs: 40,
      );

      final category = resolvePetSpeechCategory(
        petState: state,
        todaySummary: moderate,
        now: DateTime(2026, 4, 15, 19, 0),
      );

      expect(category, PetSpeechCategory.cheer);
    });

    test('予定があるのに実績が無い日は plannedWorkout になり、実績が入ると通常判定に戻る', () {
      final state = PetState(
        streakDays: 2,
        lastRecordDate: DateTime(2026, 4, 14),
      );
      final now = DateTime(2026, 4, 15, 12, 0);

      // 予定あり・実績なし -> 食事未記録でも軽く促す
      expect(
        resolvePetSpeechCategory(
          petState: state,
          todaySummary: const NutritionSummary(),
          now: now,
          todayPlannedWorkoutCount: 2,
          todayDoneWorkoutCount: 0,
        ),
        PetSpeechCategory.plannedWorkout,
      );

      // 食事記録済みでも、トレ予定あり・トレ実績なしなら plannedWorkout が優先
      final balanced = _summaryFromPfc(protein: 20, fat: 100 / 9, carbs: 55);
      expect(
        resolvePetSpeechCategory(
          petState: state,
          todaySummary: balanced,
          now: now,
          todayMealCount: 1,
          todayPlannedWorkoutCount: 1,
          todayDoneWorkoutCount: 0,
        ),
        PetSpeechCategory.plannedWorkout,
      );

      // 1種目でも実績が入れば通常の食事・バランス判定へ戻る
      expect(
        resolvePetSpeechCategory(
          petState: state,
          todaySummary: balanced,
          now: now,
          todayMealCount: 1,
          todayPlannedWorkoutCount: 1,
          todayDoneWorkoutCount: 1,
        ),
        PetSpeechCategory.goodBalance,
      );

      // ただし2日以上空いているときは lonely が最優先のまま
      final lonelyState = PetState(
        streakDays: 3,
        lastRecordDate: DateTime(2026, 4, 10),
      );
      expect(
        resolvePetSpeechCategory(
          petState: lonelyState,
          todaySummary: const NutritionSummary(),
          now: now,
          todayPlannedWorkoutCount: 2,
          todayDoneWorkoutCount: 0,
        ),
        PetSpeechCategory.lonely,
      );
    });
  });

  group('generatePetSpeech（決定性・バリエーション・内容）', () {
    test('同じ入力なら毎回必ず同じセリフを返す（純粋関数・決定的）', () {
      final state = PetState(
        streakDays: 3,
        lastRecordDate: DateTime(2026, 4, 15),
      );
      final summary = _summaryFromPfc(protein: 20, fat: 100 / 9, carbs: 55);
      final now = DateTime(2026, 4, 15, 12, 0);

      final first = generatePetSpeech(
        petState: state,
        todaySummary: summary,
        now: now,
      );
      final second = generatePetSpeech(
        petState: state,
        todaySummary: summary,
        now: now,
      );

      expect(first, isNotEmpty);
      expect(first, second);
    });

    test('日付が変わると複数候補から日替わりでセリフが切り替わる', () {
      const state = PetState();
      final speeches = <String>{};

      for (var day = 1; day <= 3; day++) {
        speeches.add(
          generatePetSpeech(
            petState: state,
            todaySummary: const NutritionSummary(),
            now: DateTime(2026, 4, day, 8, 0),
          ),
        );
      }

      expect(speeches.length, greaterThanOrEqualTo(2));
    });

    test('連続記録カテゴリでは連続日数がセリフに含まれる', () {
      final state = PetState(
        streakDays: 7,
        lastRecordDate: DateTime(2026, 4, 15),
      );
      final moderate = _summaryFromPfc(
        protein: 35,
        fat: 100 / 9,
        carbs: 40,
      );

      final speech = generatePetSpeech(
        petState: state,
        todaySummary: moderate,
        now: DateTime(2026, 4, 15, 18, 0),
      );

      expect(speech, contains('7日'));
    });

    test('記録件数が変わると同日でもセリフのバリエーションが変わる', () {
      final state = PetState(
        streakDays: 1,
        lastRecordDate: DateTime(2026, 4, 15),
      );
      final balanced = _summaryFromPfc(protein: 20, fat: 100 / 9, carbs: 55);
      final now = DateTime(2026, 4, 15, 12, 0);

      final firstMealSpeech = generatePetSpeech(
        petState: state,
        todaySummary: balanced,
        now: now,
        todayMealCount: 1,
      );
      final secondMealSpeech = generatePetSpeech(
        petState: state,
        todaySummary: balanced,
        now: now,
        todayMealCount: 2,
      );

      expect(firstMealSpeech, isNot(secondMealSpeech));
    });
  });
}

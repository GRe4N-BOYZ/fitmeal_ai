import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/core/theme.dart';
import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/models/pet.dart';
import 'package:fitmeal_ai/models/workout.dart';
import 'package:fitmeal_ai/screens/home/home_screen.dart';
import 'package:fitmeal_ai/screens/main_screen.dart';
import 'package:fitmeal_ai/services/food_database.dart';
import 'package:fitmeal_ai/services/pet_speech.dart';
import 'package:fitmeal_ai/services/unit_preset_database.dart';
import 'package:fitmeal_ai/widgets/pet_character.dart';

void main() {
  final foodDb = FoodDatabase.parse(
    File('assets/foods.json').readAsStringSync(),
  );
  final unitDb = UnitPresetDatabase.parse(
    File('assets/units.json').readAsStringSync(),
  );

  group('HomeScreen キャラ・セリフ統合', () {
    testWidgets('キャラ表示・セリフ吹き出し・レベル・成長タイプ・連続記録・EXPバーが表示される', (
      WidgetTester tester,
    ) async {
      final now = DateTime(2026, 4, 15, 8, 30);
      final savedPet = PetState(
        level: 4,
        exp: 60,
        muscle: 15.0,
        stamina: 6.0,
        balance: 5.0,
        streakDays: 3,
        lastRecordDate: DateTime(2026, 4, 14),
      );
      SharedPreferences.setMockInitialValues({
        'pet_state': jsonEncode(savedPet.toMap()),
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: HomeScreen(initialDate: now),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // キャラ（Lv.4 筋肉型 -> 🐯）と空腹コンディション（1日空き）
      expect(find.byType(PetCharacter), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('pet_character_emoji'))).data,
        resolvePetEmoji(GrowthType.muscle, PetGrowthStage.juvenile),
      );
      expect(find.text('🍽️ おなかすいた'), findsOneWidget);

      // 朝の記録催促セリフが吹き出しに表示される
      final expectedSpeech = generatePetSpeech(
        petState: savedPet,
        todaySummary: const NutritionSummary(),
        now: now,
      );
      expect(find.byKey(const Key('pet_speech_bubble')), findsOneWidget);
      expect(find.text(expectedSpeech), findsOneWidget);

      // ステータス表示が維持されている
      expect(find.text('Lv.4'), findsOneWidget);
      expect(find.text('成長タイプ：筋肉型'), findsOneWidget);
      expect(find.text('連続記録 3日'), findsOneWidget);
      expect(find.text('EXP 60 / 160'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('2日以上記録が空いているときはしょんぼり状態と寂しがるセリフが表示される', (
      WidgetTester tester,
    ) async {
      final now = DateTime(2026, 4, 18, 12, 0);
      final savedPet = PetState(
        level: 2,
        exp: 30,
        muscle: 4.0,
        stamina: 4.0,
        balance: 6.0,
        streakDays: 2,
        lastRecordDate: DateTime(2026, 4, 15),
      );
      SharedPreferences.setMockInitialValues({
        'pet_state': jsonEncode(savedPet.toMap()),
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: HomeScreen(initialDate: now),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('💧 しょんぼり'), findsOneWidget);
      final expectedSpeech = generatePetSpeech(
        petState: savedPet,
        todaySummary: const NutritionSummary(),
        now: now,
      );
      expect(find.text(expectedSpeech), findsOneWidget);
    });

    testWidgets('食事タブで食事を記録してホームへ戻るとセリフ・状態・経験値・連続記録が更新される', (
      WidgetTester tester,
    ) async {
      final now = DateTime.now();
      final yesterday = DateTime(now.year, now.month, now.day - 1);

      // 昨日まで記録があり、今日はまだ未記録（空腹）かつあと1食でレベルアップする状態
      final savedPet = PetState(
        level: 1,
        exp: 90,
        muscle: 2.0,
        stamina: 2.0,
        balance: 2.0,
        streakDays: 2,
        lastRecordDate: yesterday,
      );
      SharedPreferences.setMockInitialValues({
        'pet_state': jsonEncode(savedPet.toMap()),
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MainScreen(
            foodDatabase: foodDb,
            unitPresetDatabase: unitDb,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // 初期状態: 未記録なので空腹、Lv.1、連続記録 2日
      expect(find.text('Lv.1'), findsOneWidget);
      expect(find.text('連続記録 2日'), findsOneWidget);
      expect(find.text('🍽️ おなかすいた'), findsOneWidget);

      final beforeBubbleText = tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const Key('pet_speech_bubble')),
              matching: find.byType(Text),
            ),
          )
          .data;

      // 食事タブへ移動
      await tester.tap(find.text('食事'));
      await tester.pumpAndSettle();

      // 昼食スロットから「ごはん」を追加
      await tester.ensureVisible(find.byKey(const Key('empty_slot_lunch')));
      await tester.tap(find.byKey(const Key('empty_slot_lunch')));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ActionChip, 'ごはん'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('保存'));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      // ホームタブへ戻る
      await tester.tap(find.text('ホーム'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // レベルアップ・連続記録+1・元気状態・セリフ更新・レベルアップ演出が反映されている
      expect(find.text('Lv.2'), findsOneWidget);
      expect(find.text('連続記録 3日'), findsOneWidget);
      expect(find.text('✨ 元気'), findsOneWidget);
      expect(find.byKey(const Key('pet_level_up_badge')), findsOneWidget);

      final afterBubbleText = tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const Key('pet_speech_bubble')),
              matching: find.byType(Text),
            ),
          )
          .data;
      expect(afterBubbleText, isNot(beforeBubbleText));
    });

    testWidgets('今日の筋トレ予定があり実績が無い日はキャラが軽く促すセリフを表示し、予定だけではカレンダー記録日にしない', (
      WidgetTester tester,
    ) async {
      final now = DateTime(2026, 4, 15, 14, 0);
      final savedPet = PetState(
        level: 2,
        exp: 40,
        streakDays: 2,
        lastRecordDate: DateTime(2026, 4, 14),
      );
      final plannedWorkout = Workout(
        exerciseName: 'ベンチプレス',
        weight: 60,
        reps: 10,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 15, 9, 0),
        status: WorkoutStatus.planned,
      );

      SharedPreferences.setMockInitialValues({
        'pet_state': jsonEncode(savedPet.toMap()),
        'workouts': [jsonEncode(plannedWorkout.toMap())],
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: HomeScreen(initialDate: now),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final expectedSpeech = generatePetSpeech(
        petState: savedPet,
        todaySummary: const NutritionSummary(),
        now: now,
        todayPlannedWorkoutCount: 1,
        todayDoneWorkoutCount: 0,
      );
      expect(find.text(expectedSpeech), findsOneWidget);
      // 予定のみでは週間カレンダーの記録日にならないこと
      expect(find.text('0 / 7日'), findsOneWidget);
    });
  });
}

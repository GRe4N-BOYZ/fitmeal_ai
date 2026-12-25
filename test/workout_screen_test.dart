import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/core/theme.dart';
import 'package:fitmeal_ai/models/pet.dart';
import 'package:fitmeal_ai/models/workout.dart';
import 'package:fitmeal_ai/models/workout_menu.dart';
import 'package:fitmeal_ai/models/workout_menu_exercise.dart';
import 'package:fitmeal_ai/screens/home/home_screen.dart';
import 'package:fitmeal_ai/screens/workout/workout_screen.dart';
import 'package:fitmeal_ai/services/pet_storage.dart';
import 'package:fitmeal_ai/services/workout_storage.dart';

void main() {
  testWidgets('日付ナビで対象日の記録と総ボリュームだけを表示し、種目カードが全幅になっている', (
    WidgetTester tester,
  ) async {
    final today = DateTime(2026, 4, 15);
    final yesterdayWorkout = Workout(
      exerciseName: 'デッドリフト',
      weight: 100,
      reps: 5,
      sets: 3,
      rir: 1,
      date: DateTime(2026, 4, 14, 19, 0),
    ); // 1500
    final todayBench = Workout(
      exerciseName: 'ベンチプレス',
      weight: 60,
      reps: 8,
      sets: 3,
      rir: 2,
      date: DateTime(2026, 4, 15, 18, 0),
    ); // 1440
    final todaySquat = Workout(
      exerciseName: 'スクワット',
      weight: 80,
      reps: 10,
      sets: 3,
      rir: 2,
      date: DateTime(2026, 4, 15, 18, 30),
    ); // 2400

    SharedPreferences.setMockInitialValues({
      'workouts': [
        jsonEncode(yesterdayWorkout.toMap()),
        jsonEncode(todayBench.toMap()),
        jsonEncode(todaySquat.toMap()),
      ],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: WorkoutScreen(initialDate: today),
      ),
    );
    await tester.pumpAndSettle();

    // 初期表示は今日: 今日の2種目と総ボリューム 3840 kg が表示される
    expect(find.text('今日のトレーニング'), findsOneWidget);
    expect(find.text('2026年4月15日（今日）'), findsOneWidget);
    expect(find.text('ベンチプレス'), findsOneWidget);
    expect(find.text('スクワット'), findsOneWidget);
    expect(find.text('デッドリフト'), findsNothing);
    expect(find.text('60kg × 8回 × 3セット'), findsOneWidget);
    expect(find.text('ボリューム 1440 kg'), findsOneWidget);
    expect(find.text('総ボリューム  3840 kg'), findsOneWidget);
    expect(find.text('2 種目'), findsOneWidget);
    expect(find.text('6 セット'), findsOneWidget);

    // カードが全幅（画面幅 - 左右パディング32px）になっていること
    final screenWidth = tester.getSize(find.byType(Scaffold)).width;
    final cardWidth = tester
        .getSize(find.byKey(const Key('workout_card_ベンチプレス_1')))
        .width;
    expect(cardWidth, closeTo(screenWidth - 32, 0.1));

    // 前日へ切り替え
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();

    expect(find.text('4月14日のトレーニング'), findsOneWidget);
    expect(find.text('2026年4月14日'), findsOneWidget);
    expect(find.text('デッドリフト'), findsOneWidget);
    expect(find.text('ベンチプレス'), findsNothing);
    expect(find.text('総ボリューム  1500 kg'), findsOneWidget);

    // 翌日へ戻す
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();

    expect(find.text('今日のトレーニング'), findsOneWidget);
    expect(find.text('ベンチプレス'), findsOneWidget);
  });

  testWidgets('「＋種目を追加」から記録すると一覧・保存・育成状態が更新され、編集では経験値が二重加算されない', (
    WidgetTester tester,
  ) async {
    final today = DateTime(2026, 4, 15);
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: WorkoutScreen(initialDate: today),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('workout_empty_card')), findsOneWidget);

    // 「＋種目を追加」をタップ
    await tester.tap(find.byKey(const Key('add_workout_button')));
    await tester.pumpAndSettle();

    // ベンチプレスを選んで重量 60kg / 8回 / 3セット で保存
    await tester.tap(find.widgetWithText(ChoiceChip, 'ベンチプレス'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('weight_field')));
    await tester.enterText(find.byKey(const Key('weight_field')), '60');
    await tester.enterText(find.byKey(const Key('reps_field')), '8');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('save_workout_button')));
    await tester.tap(find.byKey(const Key('save_workout_button')));
    await tester.pumpAndSettle();

    // 今日の記録に表示され、ストレージと育成状態が更新されている
    expect(find.text('ベンチプレス'), findsOneWidget);
    expect(find.text('60kg × 8回 × 3セット'), findsOneWidget);
    expect(find.text('総ボリューム  1440 kg'), findsOneWidget);

    final storedWorkouts = await WorkoutStorage().loadWorkouts();
    expect(storedWorkouts.length, 1);

    final petAfterAdd = await PetStorage().loadPetState();
    expect(petAfterAdd.exp, greaterThan(0));
    expect(petAfterAdd.muscle, greaterThan(PetState.initialParameter));
    expect(petAfterAdd.streakDays, 1);

    // カードをタップして編集画面を開き、重量を +2.5kg して更新
    await tester.tap(find.byKey(const Key('workout_card_ベンチプレス_0')));
    await tester.pumpAndSettle();

    expect(find.text('筋トレを編集'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('weight_increment')));
    await tester.tap(find.byKey(const Key('weight_increment')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('save_workout_button')));
    await tester.tap(find.byKey(const Key('save_workout_button')));
    await tester.pumpAndSettle();

    expect(find.text('62.5kg × 8回 × 3セット'), findsOneWidget);

    // 編集保存では経験値・筋肉が二重加算されないこと
    final petAfterEdit = await PetStorage().loadPetState();
    expect(petAfterEdit.exp, petAfterAdd.exp);
    expect(petAfterEdit.muscle, petAfterAdd.muscle);
  });

  testWidgets('「メニューから開始」で保存済みメニューを選ぶと種目群が今日の記録として展開される', (
    WidgetTester tester,
  ) async {
    final today = DateTime(2026, 4, 15);
    const savedMenu = WorkoutMenu(
      name: '胸・脚メニュー',
      exercises: [
        WorkoutMenuExercise(
          exerciseName: 'ベンチプレス',
          weight: 60,
          reps: 8,
          sets: 3,
          rir: 2,
        ),
        WorkoutMenuExercise(
          exerciseName: 'スクワット',
          weight: 80,
          reps: 10,
          sets: 3,
          rir: 2,
        ),
      ],
    );

    SharedPreferences.setMockInitialValues({
      'workout_menus': [jsonEncode(savedMenu.toMap())],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: WorkoutScreen(initialDate: today),
      ),
    );
    await tester.pumpAndSettle();

    // 「メニューから開始」をタップして保存済みメニューを選択
    await tester.tap(find.byKey(const Key('start_from_menu_button')));
    await tester.pumpAndSettle();

    expect(find.text('胸・脚メニュー'), findsOneWidget);
    await tester.tap(find.text('このメニューで開始'));
    await tester.pumpAndSettle();

    // 2種目が今日の記録として展開され、総ボリュームと育成状態が更新される
    expect(find.text('ベンチプレス'), findsOneWidget);
    expect(find.text('スクワット'), findsOneWidget);
    expect(find.text('総ボリューム  3840 kg'), findsOneWidget);
    expect(find.text('2 種目'), findsOneWidget);

    final stored = await WorkoutStorage().loadWorkouts();
    expect(stored.length, 2);

    final pet = await PetStorage().loadPetState();
    expect(pet.exp, greaterThan(0));
    expect(pet.muscle, greaterThan(PetState.initialParameter));
    expect(pet.streakDays, 1);
  });

  testWidgets('筋トレだけの日も HomeScreen の週間カレンダーに記録日として反映される', (
    WidgetTester tester,
  ) async {
    final today = DateTime(2026, 4, 15, 19, 0);
    final workoutOnlyDay = Workout(
      exerciseName: 'ベンチプレス',
      weight: 60,
      reps: 8,
      sets: 3,
      rir: 2,
      date: DateTime(2026, 4, 15, 18, 0),
    );

    SharedPreferences.setMockInitialValues({
      'workouts': [jsonEncode(workoutOnlyDay.toMap())],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: HomeScreen(initialDate: today),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('1 / 7日'), findsOneWidget);
    expect(
      find.byKey(const Key('weekly_day_recorded_2026-04-15')),
      findsOneWidget,
    );
  });
}

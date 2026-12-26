import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/core/theme.dart';
import 'package:fitmeal_ai/models/pet.dart';
import 'package:fitmeal_ai/models/weight_record.dart';
import 'package:fitmeal_ai/models/workout.dart';
import 'package:fitmeal_ai/models/workout_menu.dart';
import 'package:fitmeal_ai/models/workout_menu_exercise.dart';
import 'package:fitmeal_ai/screens/home/home_screen.dart';
import 'package:fitmeal_ai/screens/workout/workout_screen.dart';
import 'package:fitmeal_ai/screens/workout/workout_sheets.dart';
import 'package:fitmeal_ai/services/pet_storage.dart';
import 'package:fitmeal_ai/services/workout_menu_storage.dart';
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

  testWidgets('ボトムシートで複数プリセットを組み合わせて予定登録でき、予定表示・達成率・育成未発火が正しい', (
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

    // 「＋種目を追加」でモーダルが開く
    await tester.tap(find.byKey(const Key('add_workout_button')));
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutComposerSheet), findsOneWidget);

    // 予定モードに切り替え
    await tester.tap(find.byKey(const Key('sheet_status_planned')));
    await tester.pumpAndSettle();

    // 胸: ベンチプレス（60kg × 10回 × 3セット = 1800kg）
    await tester.tap(find.widgetWithText(ChoiceChip, 'ベンチプレス'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('weight_field')));
    await tester.enterText(find.byKey(const Key('weight_field')), '60');
    await tester.pumpAndSettle();

    // 脚へ切り替えてスクワットも組み合わせる（80kg × 10回 × 3セット = 2400kg）
    await tester.ensureVisible(find.byKey(const Key('body_part_chip_legs')));
    await tester.tap(find.byKey(const Key('body_part_chip_legs')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'スクワット'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('weight_field')));
    await tester.enterText(find.byKey(const Key('weight_field')), '80');
    await tester.pumpAndSettle();

    // 2種目を予定として登録
    await tester.tap(find.byKey(const Key('save_workout_button')));
    await tester.pumpAndSettle();

    // 予定カードとして薄く表示され、「予定」バッジが出る
    expect(find.byKey(const Key('workout_planned_badge_0')), findsOneWidget);
    expect(find.byKey(const Key('workout_planned_badge_1')), findsOneWidget);
    expect(find.text('タップして実績入力'), findsNWidgets(2));
    expect(
      find.descendant(
        of: find.byKey(const Key('workout_card_ベンチプレス_0')),
        matching: find.byType(Opacity),
      ),
      findsOneWidget,
    );

    // 実績ボリュームは 0kg、達成率 0%、日次ギャップ -4200 kg
    expect(find.text('総ボリューム  0 kg'), findsOneWidget);
    expect(find.text('予定達成率'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('差 -4200 kg'), findsOneWidget);

    // 予定登録だけでは育成状態（経験値・筋肉・連続記録）は一切増えない
    final pet = await PetStorage().loadPetState();
    expect(pet.exp, 0);
    expect(pet.muscle, PetState.initialParameter);
    expect(pet.streakDays, 0);
  });

  testWidgets('予定カードをタップすると予定値初期値で実績入力でき、記録後にギャップ・達成率・育成連動が反映される', (
    WidgetTester tester,
  ) async {
    final today = DateTime(2026, 4, 15);
    final plannedBench = Workout(
      exerciseName: 'ベンチプレス',
      weight: 60,
      reps: 10,
      sets: 3,
      rir: 2,
      date: DateTime(2026, 4, 15, 10, 0),
      status: WorkoutStatus.planned,
    ); // 予定 1800kg
    final plannedSquat = Workout(
      exerciseName: 'スクワット',
      weight: 80,
      reps: 10,
      sets: 3,
      rir: 2,
      date: DateTime(2026, 4, 15, 10, 5),
      status: WorkoutStatus.planned,
    ); // 予定 2400kg

    SharedPreferences.setMockInitialValues({
      'workouts': [
        jsonEncode(plannedBench.toMap()),
        jsonEncode(plannedSquat.toMap()),
      ],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: WorkoutScreen(initialDate: today),
      ),
    );
    await tester.pumpAndSettle();

    // 予定のベンチプレスをタップ -> 実績入力モーダルが開き予定値が初期値になっている
    await tester.tap(find.byKey(const Key('workout_card_ベンチプレス_0')));
    await tester.pumpAndSettle();

    expect(find.byType(WorkoutEditSheet), findsOneWidget);
    expect(find.text('実績を入力'), findsOneWidget);
    expect(find.byKey(const Key('planned_target_banner')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('weight_field')))
          .controller!
          .text,
      '60',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('reps_field')))
          .controller!
          .text,
      '10',
    );

    // 実際は8回だったとして記録（1440kg、予定との差 -360kg）
    await tester.ensureVisible(find.byKey(const Key('reps_field')));
    await tester.enterText(find.byKey(const Key('reps_field')), '8');
    await tester.pumpAndSettle();
    expect(find.text('-360 kg'), findsOneWidget);

    await tester.tap(find.byKey(const Key('save_workout_button')));
    await tester.pumpAndSettle();

    // ベンチプレスは実績へ切り替わり、種目ごとの差と日次達成率（1440 / 4200 = 34%）が表示される
    expect(find.byKey(const Key('workout_done_badge_0')), findsOneWidget);
    expect(find.text('差 -360 kg'), findsOneWidget);
    expect(find.text('総ボリューム  1440 kg'), findsOneWidget);
    expect(find.text('34%'), findsOneWidget);
    expect(find.text('差 -2760 kg'), findsOneWidget);

    // 実績を記録したタイミングで初めて経験値・筋肉・連続記録が加算される
    final petAfterFirstDone = await PetStorage().loadPetState();
    expect(petAfterFirstDone.exp, greaterThan(0));
    expect(petAfterFirstDone.muscle, greaterThan(PetState.initialParameter));
    expect(petAfterFirstDone.streakDays, 1);

    // スクワットも予定超え（90kg × 10回 × 3セット = 2700kg、差 +300kg）で実績記録
    await tester.ensureVisible(find.byKey(const Key('workout_card_スクワット_1')));
    await tester.tap(find.byKey(const Key('workout_card_スクワット_1')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('weight_field')));
    await tester.enterText(find.byKey(const Key('weight_field')), '90');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('save_workout_button')));
    await tester.pumpAndSettle();

    expect(find.text('差 +300 kg'), findsOneWidget);
    expect(find.text('総ボリューム  4140 kg'), findsOneWidget);
    expect(find.text('99%'), findsOneWidget);
    expect(find.text('差 -60 kg'), findsOneWidget);
  });

  testWidgets('モーダル内で検索・自由入力・前回自動入力・メニュー保存と予定展開まで完結できる', (
    WidgetTester tester,
  ) async {
    final today = DateTime(2026, 4, 15);
    final pastBench = Workout(
      exerciseName: 'ベンチプレス',
      weight: 62.5,
      reps: 8,
      sets: 3,
      rir: 1,
      date: DateTime(2026, 4, 13, 18, 0),
    );

    SharedPreferences.setMockInitialValues({
      'workouts': [jsonEncode(pastBench.toMap())],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: WorkoutScreen(initialDate: today),
      ),
    );
    await tester.pumpAndSettle();

    // モーダルを開く
    await tester.tap(find.byKey(const Key('add_workout_button')));
    await tester.pumpAndSettle();

    // ひらがな検索でベンチプレスを選択 -> 前回値 62.5kg が自動入力される
    await tester.enterText(find.byKey(const Key('exercise_search_field')), 'べんち');
    await tester.pumpAndSettle();
    final candidates = find.byKey(const Key('exercise_search_candidates'));
    expect(candidates, findsOneWidget);
    await tester.tap(
      find.descendant(of: candidates, matching: find.text('ベンチプレス')),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextField>(find.byKey(const Key('weight_field')))
          .controller!
          .text,
      '62.5',
    );

    // 自由入力でカスタム種目を追加
    await tester.ensureVisible(find.byKey(const Key('exercise_search_field')));
    await tester.enterText(
      find.byKey(const Key('exercise_search_field')),
      'ケーブルフライ',
    );
    await tester.tap(find.byKey(const Key('add_custom_exercise_button')));
    await tester.pumpAndSettle();

    // モーダル内でメニューとして保存
    await tester.ensureVisible(find.byKey(const Key('save_as_menu_checkbox')));
    await tester.tap(find.byKey(const Key('save_as_menu_checkbox')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('menu_name_field')));
    await tester.enterText(find.byKey(const Key('menu_name_field')), '胸カスタム');
    await tester.ensureVisible(find.byKey(const Key('save_menu_only_button')));
    await tester.tap(find.byKey(const Key('save_menu_only_button')));
    await tester.pumpAndSettle();

    // 保存済みメニュータブへ切り替わり、「胸カスタム」を「予定として追加」できる
    expect(find.text('胸カスタム'), findsOneWidget);
    final savedMenus = await WorkoutMenuStorage().loadMenus();
    expect(savedMenus.length, 1);
    expect(savedMenus.first.exercises.length, 2);

    await tester.tap(find.byKey(const Key('menu_add_planned_0')));
    await tester.pumpAndSettle();

    // 2種目が予定として追加され、経験値は増えない
    expect(find.text('ベンチプレス'), findsOneWidget);
    expect(find.text('ケーブルフライ'), findsOneWidget);
    expect(find.text('タップして実績入力'), findsNWidgets(2));
    final pet = await PetStorage().loadPetState();
    expect(pet.exp, 0);
  });

  testWidgets('自重種目（アブローラー）は重量空欄で登録でき、合計回数・推定負荷・推定消費カロリー・達成率が正しく表示される', (
    WidgetTester tester,
  ) async {
    final today = DateTime(2026, 4, 15);
    final previousAbRoller = Workout(
      exerciseName: 'アブローラー',
      weight: 0,
      reps: 10,
      sets: 3,
      rir: 2,
      date: DateTime(2026, 4, 13, 18, 0),
      isBodyweight: true,
    );

    SharedPreferences.setMockInitialValues({
      'workouts': [jsonEncode(previousAbRoller.toMap())],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: WorkoutScreen(initialDate: today),
      ),
    );
    await tester.pumpAndSettle();

    // 「＋種目を追加」-> 予定としてアブローラーを追加（重量空欄でも保存可能）
    await tester.tap(find.byKey(const Key('add_workout_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('sheet_status_planned')));
    await tester.pumpAndSettle();

    // 表記ゆれ検索（あぶろら）でアブローラーを選択
    await tester.enterText(
      find.byKey(const Key('exercise_search_field')),
      'あぶろら',
    );
    await tester.pumpAndSettle();
    final candidates = find.byKey(const Key('exercise_search_candidates'));
    await tester.tap(
      find.descendant(of: candidates, matching: find.text('アブローラー')),
    );
    await tester.pumpAndSettle();

    // 自重トグルが ON になっており、重量欄を空欄にしても保存できる
    final toggle = tester.widget<SwitchListTile>(
      find.byKey(const Key('bodyweight_toggle')),
    );
    expect(toggle.value, isTrue);

    await tester.ensureVisible(find.byKey(const Key('weight_field')));
    await tester.enterText(find.byKey(const Key('weight_field')), '');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('save_workout_button')));
    await tester.pumpAndSettle();

    // 自重予定カードと達成率0%（破綻しない）が表示される
    expect(find.byKey(const Key('workout_bodyweight_badge_1')), findsOneWidget);
    expect(find.text('自重 × 10回 × 3セット'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);

    // 予定をタップして 12回×3セット=36回 で実績記録（達成率 120%、前回30回から合計回数UP）
    await tester.tap(find.byKey(const Key('workout_card_アブローラー_1')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('reps_field')));
    await tester.enterText(find.byKey(const Key('reps_field')), '12');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('save_workout_button')));
    await tester.pumpAndSettle();

    // 達成率120%・合計回数UP・推定消費カロリー（65kg仮定明記）が表示される
    expect(find.text('120%'), findsOneWidget);
    expect(find.text('📈 合計回数UP'), findsOneWidget);
    expect(
      find.byKey(const Key('workout_summary_estimated_calories')),
      findsOneWidget,
    );
    expect(find.textContaining('推定消費 約'), findsWidgets);
    expect(find.textContaining('体重65kg仮定'), findsWidgets);
  });

  testWidgets('体重記録がある場合は65kg仮定ではなく最新体重を使って推定消費カロリーを表示する', (
    WidgetTester tester,
  ) async {
    final today = DateTime(2026, 4, 15);
    final weightRecord = WeightRecord(
      weightKg: 72.0,
      recordedAt: DateTime(2026, 4, 15, 7, 0),
      source: WeightSource.manual,
    );
    final workout = Workout(
      exerciseName: 'アブローラー',
      weight: 0,
      reps: 10,
      sets: 3,
      rir: 2,
      date: DateTime(2026, 4, 15, 18, 0),
      isBodyweight: true,
    );

    SharedPreferences.setMockInitialValues({
      'weight_records': [jsonEncode(weightRecord.toMap())],
      'workouts': [jsonEncode(workout.toMap())],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: WorkoutScreen(initialDate: today),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('体重72.0kg（手入力）'), findsWidgets);
    expect(find.textContaining('体重65kg仮定'), findsNothing);
    // 72kg * 0.5 * 30 = 1080 kg
    expect(find.text('総ボリューム  1080 kg'), findsOneWidget);
  });

  testWidgets('有酸素運動を時間・任意距離で登録でき、一覧表示・推定消費カロリー・stamina育成連動が正しく動く', (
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

    // 「＋種目を追加」-> 有酸素カテゴリから「ランニング」を選択
    await tester.tap(find.byKey(const Key('add_workout_button')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('body_part_chip_cardio')));
    await tester.tap(find.byKey(const Key('body_part_chip_cardio')));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ChoiceChip, 'ランニング'));
    await tester.pumpAndSettle();

    // 時間（初期30分）を +5分 -> 35分、距離に 5.5 km を入力
    await tester.ensureVisible(find.byKey(const Key('duration_increment')));
    await tester.tap(find.byKey(const Key('duration_increment')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('duration_field')))
          .controller!
          .text,
      '35',
    );

    await tester.ensureVisible(find.byKey(const Key('distance_field')));
    await tester.enterText(find.byKey(const Key('distance_field')), '5.5');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('save_workout_button')));
    await tester.pumpAndSettle();

    // 有酸素バッジ・時間/距離表記・有酸素時間サマリー・推定消費カロリーが表示される
    expect(find.byKey(const Key('workout_cardio_badge_0')), findsOneWidget);
    expect(find.text('ランニング'), findsOneWidget);
    expect(find.text('35分 / 5.5km'), findsOneWidget);
    expect(find.text('有酸素時間  35 分'), findsOneWidget);
    expect(find.text('計 5.5 km'), findsOneWidget);
    expect(
      find.byKey(const Key('workout_summary_estimated_calories')),
      findsOneWidget,
    );

    // 育成連動: stamina が伸びてスタミナ型になり、muscle は初期値のまま
    final pet = await PetStorage().loadPetState();
    expect(pet.exp, greaterThan(0));
    expect(pet.stamina, greaterThan(PetState.initialParameter));
    expect(pet.muscle, PetState.initialParameter);
    expect(pet.growthType, GrowthType.stamina);
    expect(pet.streakDays, 1);

    // 距離未入力（空欄）でも「散歩」を追加でき、時間のみで記録される
    await tester.tap(find.byKey(const Key('add_workout_button')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('body_part_chip_cardio')));
    await tester.tap(find.byKey(const Key('body_part_chip_cardio')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '散歩'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('duration_field')));
    await tester.enterText(find.byKey(const Key('duration_field')), '20');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save_workout_button')));
    await tester.pumpAndSettle();

    expect(find.text('散歩'), findsOneWidget);
    expect(find.text('20分'), findsOneWidget);
    expect(find.text('有酸素時間  55 分'), findsOneWidget);

    // カードをタップして編集（距離追加・時間変更）しても経験値は二重加算されない
    final petBeforeEdit = await PetStorage().loadPetState();
    await tester.ensureVisible(find.byKey(const Key('workout_card_散歩_1')));
    await tester.tap(find.byKey(const Key('workout_card_散歩_1')));
    await tester.pumpAndSettle();

    expect(find.text('有酸素運動を編集'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('duration_field')));
    await tester.enterText(find.byKey(const Key('duration_field')), '25');
    await tester.tap(find.byKey(const Key('save_workout_button')));
    await tester.pumpAndSettle();

    expect(find.text('25分'), findsOneWidget);
    expect(find.text('有酸素時間  60 分'), findsOneWidget);

    final petAfterEdit = await PetStorage().loadPetState();
    expect(petAfterEdit.exp, petBeforeEdit.exp);
    expect(petAfterEdit.stamina, petBeforeEdit.stamina);
  });

  testWidgets('予定の有酸素運動を実績化すると時間差・達成率・stamina育成連動が反映される', (
    WidgetTester tester,
  ) async {
    final today = DateTime(2026, 4, 15);
    final plannedWalk = Workout(
      exerciseName: 'ウォーキング',
      date: DateTime(2026, 4, 15, 7, 0),
      isCardio: true,
      durationMinutes: 30,
      status: WorkoutStatus.planned,
    );

    SharedPreferences.setMockInitialValues({
      'workouts': [jsonEncode(plannedWalk.toMap())],
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: WorkoutScreen(initialDate: today),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('0%'), findsOneWidget);
    expect(find.text('差 -30 分'), findsOneWidget);

    // 予定カードをタップして 36分 で実績記録（達成率 120%、差 +6分）
    await tester.tap(find.byKey(const Key('workout_card_ウォーキング_0')));
    await tester.pumpAndSettle();

    expect(find.text('実績を入力'), findsOneWidget);
    expect(find.byKey(const Key('planned_target_banner')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('duration_field')));
    await tester.enterText(find.byKey(const Key('duration_field')), '36');
    await tester.pumpAndSettle();

    expect(find.text('+6分'), findsOneWidget);

    await tester.tap(find.byKey(const Key('save_workout_button')));
    await tester.pumpAndSettle();

    expect(find.text('120%'), findsOneWidget);
    expect(find.text('差 +6分'), findsOneWidget);

    final pet = await PetStorage().loadPetState();
    expect(pet.stamina, greaterThan(PetState.initialParameter));
    expect(pet.muscle, PetState.initialParameter);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/core/theme.dart';
import 'package:fitmeal_ai/models/workout.dart';
import 'package:fitmeal_ai/screens/workout/add_workout_screen.dart';

void main() {
  /// AddWorkoutScreen を開いて、保存時に返ってきた Workout を受け取るテスト用ホスト。
  Future<void> openAddWorkoutScreen(
    WidgetTester tester, {
    required void Function(Workout?) onResult,
    List<Workout> history = const [],
    Workout? initialWorkout,
    DateTime? targetDate,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                final result = await Navigator.push<Workout>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AddWorkoutScreen(
                      workoutHistory: history,
                      initialWorkout: initialWorkout,
                      targetDate: targetDate,
                    ),
                  ),
                );
                onResult(result);
              },
              child: const Text('開く'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();
  }

  testWidgets('部位別プリセットから種目を選ぶと前回記録が自動入力され「前回: 60kg × 8回 × 3セット」が表示される', (
    WidgetTester tester,
  ) async {
    Workout? saved;
    final history = [
      Workout(
        exerciseName: 'ベンチプレス',
        weight: 55,
        reps: 8,
        sets: 3,
        rir: 2,
        date: DateTime(2026, 4, 10, 18, 0),
      ),
      Workout(
        exerciseName: 'ベンチプレス',
        weight: 60,
        reps: 8,
        sets: 3,
        rir: 1,
        date: DateTime(2026, 4, 14, 18, 0),
      ),
    ];

    await openAddWorkoutScreen(
      tester,
      history: history,
      onResult: (result) => saved = result,
    );

    // 部位「胸」のプリセットチップ「ベンチプレス」をタップ
    final presetsSection = find.byKey(const Key('body_part_presets_section'));
    await tester.tap(
      find.descendant(
        of: presetsSection,
        matching: find.widgetWithText(ChoiceChip, 'ベンチプレス'),
      ),
    );
    await tester.pumpAndSettle();

    // 前回記録バナーと自動入力値を確認
    expect(find.text('前回: 60kg × 8回 × 3セット'), findsOneWidget);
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
      '8',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('sets_field')))
          .controller!
          .text,
      '3',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('rir_field')))
          .controller!
          .text,
      '1',
    );
    expect(find.text('1440 kg'), findsOneWidget);

    // そのままワンタップで保存できる
    await tester.ensureVisible(find.byKey(const Key('save_workout_button')));
    await tester.tap(find.byKey(const Key('save_workout_button')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.exerciseName, 'ベンチプレス');
    expect(saved!.weight, 60);
    expect(saved!.reps, 8);
    expect(saved!.sets, 3);
    expect(saved!.rir, 1);
  });

  testWidgets('最近やった種目と部位切り替えチップが機能する', (WidgetTester tester) async {
    final history = [
      Workout(
        exerciseName: 'スクワット',
        weight: 82.5,
        reps: 6,
        sets: 4,
        rir: 2,
        date: DateTime(2026, 4, 14, 19, 0),
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: AddWorkoutScreen(workoutHistory: history),
      ),
    );
    await tester.pumpAndSettle();

    // 「最近やった種目」からスクワットを選択
    final recentSection = find.byKey(const Key('recent_workouts_section'));
    expect(recentSection, findsOneWidget);
    await tester.tap(
      find.descendant(
        of: recentSection,
        matching: find.widgetWithText(ActionChip, 'スクワット'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('前回: 82.5kg × 6回 × 4セット'), findsOneWidget);

    // 部位チップ「背中」へ切り替えると「懸垂」などが表示される
    await tester.tap(find.byKey(const Key('body_part_chip_back')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, '懸垂'), findsOneWidget);

    // 初回実施の自重種目「懸垂」を選ぶと重量 0kg がセットされる
    await tester.tap(find.widgetWithText(ChoiceChip, '懸垂'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('weight_field')))
          .controller!
          .text,
      '0',
    );
  });

  testWidgets('重量2.5kg刻み・回数/セット/RIR1刻みのステッパーと直接入力が両方使える', (
    WidgetTester tester,
  ) async {
    Workout? saved;
    await openAddWorkoutScreen(
      tester,
      onResult: (result) => saved = result,
    );

    // 自由入力のカスタム種目名を入力
    await tester.enterText(
      find.byKey(const Key('exercise_search_field')),
      'ケーブルクロスオーバー',
    );
    await tester.pumpAndSettle();

    // 重量を直接 50 と入力してから +2.5kg を2回、-2.5kg を1回 -> 52.5kg
    await tester.ensureVisible(find.byKey(const Key('weight_field')));
    await tester.enterText(find.byKey(const Key('weight_field')), '50');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('weight_increment')));
    await tester.tap(find.byKey(const Key('weight_increment')));
    await tester.tap(find.byKey(const Key('weight_decrement')));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextField>(find.byKey(const Key('weight_field')))
          .controller!
          .text,
      '52.5',
    );

    // 回数（初期10）を +1 -> 11
    await tester.ensureVisible(find.byKey(const Key('reps_increment')));
    await tester.tap(find.byKey(const Key('reps_increment')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('reps_field')))
          .controller!
          .text,
      '11',
    );

    // セット数（初期3）を +1 -> 4
    await tester.ensureVisible(find.byKey(const Key('sets_increment')));
    await tester.tap(find.byKey(const Key('sets_increment')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('sets_field')))
          .controller!
          .text,
      '4',
    );

    // RIR（初期2）を -1 を3回押しても下限 0 で止まる
    await tester.ensureVisible(find.byKey(const Key('rir_decrement')));
    await tester.tap(find.byKey(const Key('rir_decrement')));
    await tester.tap(find.byKey(const Key('rir_decrement')));
    await tester.tap(find.byKey(const Key('rir_decrement')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('rir_field')))
          .controller!
          .text,
      '0',
    );

    // 保存してカスタム種目と増減結果が反映されていることを確認
    await tester.ensureVisible(find.byKey(const Key('save_workout_button')));
    await tester.tap(find.byKey(const Key('save_workout_button')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.exerciseName, 'ケーブルクロスオーバー');
    expect(saved!.weight, 52.5);
    expect(saved!.reps, 11);
    expect(saved!.sets, 4);
    expect(saved!.rir, 0);
  });

  testWidgets('検索欄でひらがな検索して候補から選択できる', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const AddWorkoutScreen(workoutHistory: []),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('exercise_search_field')),
      'でっど',
    );
    await tester.pumpAndSettle();

    final candidatesCard = find.byKey(const Key('exercise_search_candidates'));
    expect(candidatesCard, findsOneWidget);
    await tester.tap(
      find.descendant(
        of: candidatesCard,
        matching: find.text('デッドリフト'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextField>(find.byKey(const Key('exercise_search_field')))
          .controller!
          .text,
      'デッドリフト',
    );
  });

  testWidgets('有酸素プリセットを選ぶと時間・任意距離の入力欄に切り替わり保存できる', (
    WidgetTester tester,
  ) async {
    Workout? saved;
    await openAddWorkoutScreen(
      tester,
      onResult: (result) => saved = result,
    );

    // カテゴリ「有酸素」から「サイクリング」を選択
    await tester.ensureVisible(find.byKey(const Key('body_part_chip_cardio')));
    await tester.tap(find.byKey(const Key('body_part_chip_cardio')));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ChoiceChip, 'サイクリング'));
    await tester.pumpAndSettle();

    // 時間入力欄が表示され、初期値 30 分・距離空欄になっている
    expect(find.byKey(const Key('duration_field')), findsOneWidget);
    expect(find.byKey(const Key('distance_field')), findsOneWidget);
    expect(find.byKey(const Key('weight_field')), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('duration_field')))
          .controller!
          .text,
      '30',
    );

    await tester.ensureVisible(find.byKey(const Key('duration_field')));
    await tester.enterText(find.byKey(const Key('duration_field')), '45');
    await tester.enterText(find.byKey(const Key('distance_field')), '12.5');
    await tester.pumpAndSettle();

    expect(find.text('45分 / 12.5km'), findsOneWidget);
    expect(find.byKey(const Key('calories_preview_text')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('save_workout_button')));
    await tester.tap(find.byKey(const Key('save_workout_button')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.exerciseName, 'サイクリング');
    expect(saved!.isCardio, isTrue);
    expect(saved!.isBodyweight, isFalse);
    expect(saved!.durationMinutes, 45);
    expect(saved!.distanceKm, 12.5);
  });
}

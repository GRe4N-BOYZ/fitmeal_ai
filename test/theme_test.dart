import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/core/theme.dart';
import 'package:fitmeal_ai/main.dart';
import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/models/workout.dart';
import 'package:fitmeal_ai/screens/home/home_screen.dart';
import 'package:fitmeal_ai/screens/main_screen.dart';
import 'package:fitmeal_ai/screens/meal/add_meal_screen.dart';
import 'package:fitmeal_ai/screens/meal/meal_screen.dart';
import 'package:fitmeal_ai/screens/workout/add_workout_screen.dart';
import 'package:fitmeal_ai/services/food_database.dart';
import 'package:fitmeal_ai/services/unit_preset_database.dart';

void main() {
  setUpAll(() {
    // ユニットテスト単体でも google_fonts の内部バインディング参照が動作するように初期化する
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  group('AppTheme / AppColors テーマ基盤', () {
    test('ライトテーマの配色・角丸・タイポグラフィ・コンポーネントテーマが定義されている', () {
      final theme = AppTheme.lightTheme;

      expect(theme.useMaterial3, isTrue);
      expect(theme.brightness, Brightness.light);
      expect(theme.scaffoldBackgroundColor, AppColors.background);

      // カードは純白 + 角丸20
      expect(theme.cardTheme.color, AppColors.cardSurface);
      final cardShape = theme.cardTheme.shape as RoundedRectangleBorder;
      expect(cardShape.borderRadius, BorderRadius.circular(AppTheme.cardRadius));
      expect(AppTheme.cardRadius, 20);

      // ボタンと入力欄は角丸16
      final buttonShape =
          theme.filledButtonTheme.style?.shape?.resolve({})
              as RoundedRectangleBorder;
      expect(
        buttonShape.borderRadius,
        BorderRadius.circular(AppTheme.buttonRadius),
      );
      expect(AppTheme.buttonRadius, 16);

      final inputBorder =
          theme.inputDecorationTheme.border as OutlineInputBorder;
      expect(
        inputBorder.borderRadius,
        BorderRadius.circular(AppTheme.buttonRadius),
      );

      // AppBar / NavigationBar テーマ
      expect(theme.appBarTheme.backgroundColor, AppColors.background);
      expect(theme.appBarTheme.centerTitle, isTrue);
      expect(theme.navigationBarTheme.backgroundColor, AppColors.cardSurface);

      // タイポグラフィ階層（数値強調 > 見出し > 本文）
      final textTheme = theme.textTheme;
      expect(
        textTheme.headlineMedium!.fontSize!,
        greaterThan(textTheme.titleLarge!.fontSize!),
      );
      expect(
        textTheme.titleLarge!.fontSize!,
        greaterThan(textTheme.titleMedium!.fontSize!),
      );
      expect(
        textTheme.titleMedium!.fontSize!,
        greaterThan(textTheme.bodyMedium!.fontSize!),
      );
      expect(textTheme.headlineMedium!.fontWeight, FontWeight.w800);
      expect(textTheme.headlineSmall!.fontWeight, FontWeight.bold);
      expect(textTheme.titleLarge!.fontWeight, FontWeight.bold);
      expect(textTheme.bodyMedium!.fontWeight, FontWeight.normal);
      expect(textTheme.labelLarge!.fontWeight, FontWeight.bold);
      expect(textTheme.labelMedium!.fontWeight, FontWeight.w600);

      // google_fonts の Noto Sans JP が全テキスト・コンポーネントテーマに適用され、
      // 各ウェイト（標準・太字・極太）に対応するバリアントが選ばれている
      final regularFamily = GoogleFonts.notoSansJp().fontFamily;
      final mediumFamily = GoogleFonts.notoSansJp(
        fontWeight: FontWeight.w500,
      ).fontFamily;
      final semiBoldFamily = GoogleFonts.notoSansJp(
        fontWeight: FontWeight.w600,
      ).fontFamily;
      final boldFamily = GoogleFonts.notoSansJp(
        fontWeight: FontWeight.bold,
      ).fontFamily;
      final extraBoldFamily = GoogleFonts.notoSansJp(
        fontWeight: FontWeight.w800,
      ).fontFamily;

      for (final style in [
        textTheme.displayLarge,
        textTheme.headlineMedium,
        textTheme.headlineSmall,
        textTheme.titleLarge,
        textTheme.titleMedium,
        textTheme.titleSmall,
        textTheme.bodyLarge,
        textTheme.bodyMedium,
        textTheme.bodySmall,
        textTheme.labelLarge,
        textTheme.labelMedium,
        textTheme.labelSmall,
        theme.primaryTextTheme.titleLarge,
      ]) {
        expect(style?.fontFamily, startsWith('NotoSansJP'));
      }

      // 各タイポグラフィ階層の太さに対応する Noto Sans JP バリアントを検証する
      expect(textTheme.headlineMedium?.fontFamily, extraBoldFamily);
      expect(textTheme.headlineSmall?.fontFamily, boldFamily);
      expect(textTheme.titleLarge?.fontFamily, boldFamily);
      expect(textTheme.titleMedium?.fontFamily, boldFamily);
      expect(textTheme.titleSmall?.fontFamily, boldFamily);
      expect(textTheme.bodyLarge?.fontFamily, regularFamily);
      expect(textTheme.bodyMedium?.fontFamily, regularFamily);
      expect(textTheme.bodySmall?.fontFamily, regularFamily);
      expect(textTheme.labelLarge?.fontFamily, boldFamily);
      expect(textTheme.labelMedium?.fontFamily, semiBoldFamily);
      expect(textTheme.labelSmall?.fontFamily, regularFamily);

      expect(theme.appBarTheme.titleTextStyle?.fontFamily, boldFamily);
      expect(
        theme.navigationBarTheme.labelTextStyle?.resolve({})?.fontFamily,
        mediumFamily,
      );
      expect(
        theme.navigationBarTheme.labelTextStyle
            ?.resolve({WidgetState.selected})
            ?.fontFamily,
        boldFamily,
      );
      expect(
        theme.navigationBarTheme.labelTextStyle
            ?.resolve({WidgetState.selected})
            ?.fontWeight,
        FontWeight.bold,
      );
      expect(
        theme.filledButtonTheme.style?.textStyle?.resolve({})?.fontFamily,
        boldFamily,
      );
      expect(
        theme.outlinedButtonTheme.style?.textStyle?.resolve({})?.fontFamily,
        boldFamily,
      );
      expect(
        theme.textButtonTheme.style?.textStyle?.resolve({})?.fontFamily,
        boldFamily,
      );
      expect(theme.chipTheme.labelStyle?.fontFamily, semiBoldFamily);
      expect(theme.chipTheme.labelStyle?.color, theme.colorScheme.onSurface);
      expect(
        theme.chipTheme.secondaryLabelStyle?.color,
        theme.colorScheme.onPrimaryContainer,
      );
      expect(
        theme.chipTheme.checkmarkColor,
        theme.colorScheme.onPrimaryContainer,
      );
      expect(theme.chipTheme.labelStyle?.color, isNot(Colors.white));
      expect(theme.chipTheme.secondaryLabelStyle?.color, isNot(Colors.white));

      // 栄養・経験値バーの5色は互いに重複しない
      final fixedColors = {
        AppColors.protein,
        AppColors.fat,
        AppColors.carbs,
        AppColors.calories,
        AppColors.expBar,
      };
      expect(fixedColors.length, 5);
    });

    testWidgets('HomeScreen の育成表示に数値強調スタイルと経験値バー色が適用される', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: HomeScreen(initialDate: DateTime(2026, 4, 15)),
        ),
      );
      // PetCharacter の常時待機アニメーションがあるため pump で初期ロード完了を描画する
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final levelText = tester.widget<Text>(find.text('Lv.1'));
      expect(
        levelText.style?.fontFamily,
        GoogleFonts.notoSansJp(fontWeight: FontWeight.w800).fontFamily,
      );
      expect(
        levelText.style?.fontSize,
        AppTheme.lightTheme.textTheme.headlineMedium?.fontSize,
      );
      expect(
        levelText.style?.fontWeight,
        AppTheme.lightTheme.textTheme.headlineMedium?.fontWeight,
      );

      final defaultTextStyle = DefaultTextStyle.of(
        tester.element(find.text('Lv.1')),
      );
      expect(
        defaultTextStyle.style.fontFamily,
        GoogleFonts.notoSansJp().fontFamily,
      );

      final expBar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(expBar.color, AppColors.expBar);
    });

    testWidgets('MealScreen の栄養カードにカロリーとPFCの固定カラーが適用される', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MealScreen(initialDate: DateTime(2026, 4, 15)),
        ),
      );
      await tester.pumpAndSettle();

      final dotColors = tester
          .widgetList<Container>(find.byType(Container))
          .map((container) => container.decoration)
          .whereType<BoxDecoration>()
          .where((decoration) => decoration.shape == BoxShape.circle)
          .map((decoration) => decoration.color)
          .toSet();

      expect(
        dotColors,
        containsAll(<Color>[
          AppColors.calories,
          AppColors.protein,
          AppColors.fat,
          AppColors.carbs,
        ]),
      );
    });

    testWidgets('FitmealAI は日本語ロケールと GoogleFonts Noto Sans JP テーマを適用する', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(const FitmealAI());
      // PetCharacter の常時待機アニメーションがあるため pump で初期ロード完了を描画する
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.locale, const Locale('ja'));
      expect(app.supportedLocales, contains(const Locale('ja')));
      expect(
        app.localizationsDelegates,
        containsAll(<LocalizationsDelegate<dynamic>>[
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ]),
      );

      final mainContext = tester.element(find.byType(MainScreen));
      expect(Localizations.localeOf(mainContext), const Locale('ja'));
      expect(
        Theme.of(mainContext).textTheme.bodyMedium?.fontFamily,
        GoogleFonts.notoSansJp().fontFamily,
      );
      expect(
        Theme.of(mainContext).textTheme.titleLarge?.fontFamily,
        GoogleFonts.notoSansJp(fontWeight: FontWeight.bold).fontFamily,
      );
    });

    testWidgets('食事追加画面の全チップで未選択・選択時ともに視認できる文字色が適用される', (
      WidgetTester tester,
    ) async {
      final foodDb = FoodDatabase.parse(
        File('assets/foods.json').readAsStringSync(),
      );
      final unitDb = UnitPresetDatabase.parse(
        File('assets/units.json').readAsStringSync(),
      );
      final theme = AppTheme.lightTheme;

      final recentMeals = [
        Meal(
          mealType: MealType.lunch,
          foodName: '鶏むね肉',
          quantity: 150,
          foodId: '11220',
          date: DateTime(2026, 4, 15, 12, 0),
          caloriesPer100g: 105,
          proteinPer100g: 23.3,
          fatPer100g: 1.9,
          carbsPer100g: 0.1,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: AddMealScreen(
            foodDatabase: foodDb,
            unitPresetDatabase: unitDb,
            initialMealType: MealType.breakfast,
            recentMeals: recentMeals,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 食事区分チップ（選択中: 朝食 / 未選択: 昼食）
      final selectedMealTypeStyle = DefaultTextStyle.of(
        tester.element(find.text('🍳 朝食')),
      ).style;
      expect(selectedMealTypeStyle.color, theme.colorScheme.onPrimaryContainer);

      final unselectedMealTypeStyle = DefaultTextStyle.of(
        tester.element(find.text('🍱 昼食')),
      ).style;
      expect(unselectedMealTypeStyle.color, theme.colorScheme.onSurface);

      // 最近の記録チップ（ActionChip）
      final recentChipStyle = DefaultTextStyle.of(
        tester.element(find.text('鶏むね肉')),
      ).style;
      expect(recentChipStyle.color, theme.colorScheme.onSurface);

      // よく使う食品チップ（ActionChip）
      final presetChipStyle = DefaultTextStyle.of(
        tester.element(find.text('ごはん')),
      ).style;
      expect(presetChipStyle.color, theme.colorScheme.onSurface);

      // 食品選択後の単位・量感チップ（ChoiceChip 選択/未選択）
      await tester.tap(find.widgetWithText(ActionChip, 'ごはん'));
      await tester.pumpAndSettle();

      final selectedUnitStyle = DefaultTextStyle.of(
        tester.element(find.text('1杯 (150g)')),
      ).style;
      expect(selectedUnitStyle.color, theme.colorScheme.onPrimaryContainer);

      final selectedAmountStyle = DefaultTextStyle.of(
        tester.element(find.text('ふつう')),
      ).style;
      expect(selectedAmountStyle.color, theme.colorScheme.onPrimaryContainer);

      final unselectedAmountStyle = DefaultTextStyle.of(
        tester.element(find.text('多め')),
      ).style;
      expect(unselectedAmountStyle.color, theme.colorScheme.onSurface);
    });

    testWidgets('筋トレ追加画面の全チップで未選択・選択時ともに視認できる文字色が適用される', (
      WidgetTester tester,
    ) async {
      final theme = AppTheme.lightTheme;
      final history = [
        Workout(
          exerciseName: 'スクワット',
          weight: 80,
          reps: 8,
          sets: 3,
          rir: 2,
          date: DateTime(2026, 4, 15, 18, 0),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: AddWorkoutScreen(workoutHistory: history),
        ),
      );
      await tester.pumpAndSettle();

      // 最近やった種目（ActionChip）
      final recentWorkoutStyle = DefaultTextStyle.of(
        tester.element(find.text('スクワット')),
      ).style;
      expect(recentWorkoutStyle.color, theme.colorScheme.onSurface);

      // 部位チップ（選択中: 胸 / 未選択: 背中）
      final selectedPartStyle = DefaultTextStyle.of(
        tester.element(find.text('胸')),
      ).style;
      expect(selectedPartStyle.color, theme.colorScheme.onPrimaryContainer);

      final unselectedPartStyle = DefaultTextStyle.of(
        tester.element(find.text('背中')),
      ).style;
      expect(unselectedPartStyle.color, theme.colorScheme.onSurface);

      // 種目プリセットチップ（未選択: ベンチプレス → タップして選択状態に）
      final unselectedPresetStyle = DefaultTextStyle.of(
        tester.element(find.text('ベンチプレス')),
      ).style;
      expect(unselectedPresetStyle.color, theme.colorScheme.onSurface);

      await tester.tap(find.widgetWithText(ChoiceChip, 'ベンチプレス'));
      await tester.pumpAndSettle();

      final selectedPresetStyle = DefaultTextStyle.of(
        tester.element(
          find.descendant(
            of: find.widgetWithText(ChoiceChip, 'ベンチプレス'),
            matching: find.text('ベンチプレス'),
          ),
        ),
      ).style;
      expect(selectedPresetStyle.color, theme.colorScheme.onPrimaryContainer);
    });
  });
}

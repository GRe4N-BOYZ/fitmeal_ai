import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/core/theme.dart';
import 'package:fitmeal_ai/screens/home/home_screen.dart';
import 'package:fitmeal_ai/screens/meal/meal_screen.dart';

void main() {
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
        levelText.style?.fontSize,
        AppTheme.lightTheme.textTheme.headlineMedium?.fontSize,
      );
      expect(
        levelText.style?.fontWeight,
        AppTheme.lightTheme.textTheme.headlineMedium?.fontWeight,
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
  });
}

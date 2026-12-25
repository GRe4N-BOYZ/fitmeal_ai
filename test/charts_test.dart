import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/core/theme.dart';
import 'package:fitmeal_ai/widgets/charts.dart';

void main() {
  group('グラフ軸・範囲計算の純粋関数', () {
    test('calculateNiceMaxValue がキリの良い上限値に切り上げる', () {
      expect(calculateNiceMaxValue(0), 100);
      expect(calculateNiceMaxValue(120), 150);
      expect(calculateNiceMaxValue(1830), 2000);
      expect(calculateNiceMaxValue(2450), 2500);
      expect(calculateNiceMaxValue(5200), 6000);
    });

    test('calculateNiceWeightRange が単一点でも複数点でも見やすい範囲を返す', () {
      final single = calculateNiceWeightRange(67.5, 67.5);
      expect(single.min, closeTo(66.5, 0.001));
      expect(single.max, closeTo(68.5, 0.001));

      final spread = calculateNiceWeightRange(66.8, 68.2);
      expect(spread.min, lessThan(66.8));
      expect(spread.max, greaterThan(68.2));
      expect(spread.max - spread.min, greaterThan(1.4));
    });

    test('selectXAxisLabelIndices が7日なら全日、30日なら先頭と末尾を含めて間引く', () {
      expect(selectXAxisLabelIndices(7), [0, 1, 2, 3, 4, 5, 6]);

      final thirty = selectXAxisLabelIndices(30);
      expect(thirty.first, 0);
      expect(thirty.last, 29);
      expect(thirty.length, lessThanOrEqualTo(7));
    });
  });

  group('グラフ共通ウィジェットの描画と空状態', () {
    Widget wrapWithTheme(Widget child) {
      return MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: child,
          ),
        ),
      );
    }

    testWidgets('SimpleBarChart はデータなし時に空状態を表示し、データあり時にCustomPaintを描画する', (
      WidgetTester tester,
    ) async {
      // 全日0のときは空状態
      await tester.pumpWidget(
        wrapWithTheme(
          SimpleBarChart(
            entries: [
              BarChartEntry(date: DateTime(2026, 4, 14), value: 0),
              BarChartEntry(date: DateTime(2026, 4, 15), value: 0),
            ],
            barColor: AppColors.calories,
            unitLabel: 'kcal',
          ),
        ),
      );

      expect(find.text('記録がまだありません'), findsOneWidget);
      expect(find.byType(ChartEmptyState), findsOneWidget);

      // データありのときはCustomPaintを描画（7日・30日ともに例外なく描画）
      await tester.pumpWidget(
        wrapWithTheme(
          SimpleBarChart(
            entries: List.generate(
              30,
              (i) => BarChartEntry(
                date: DateTime(2026, 3, 17 + i),
                value: i % 2 == 0 ? 1800 + i * 20.0 : 0,
              ),
            ),
            barColor: AppColors.calories,
            averageLineValue: 1950,
            unitLabel: 'kcal',
          ),
        ),
      );

      expect(find.byType(ChartEmptyState), findsNothing);
      expect(
        find.descendant(
          of: find.byType(SimpleBarChart),
          matching: find.byType(CustomPaint),
        ),
        findsOneWidget,
      );
    });

    testWidgets('StackedPfcBarChart は空状態と凡例付き積み上げ棒グラフを描画できる', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        wrapWithTheme(
          StackedPfcBarChart(
            entries: [
              PfcBarEntry(
                date: DateTime(2026, 4, 15),
                protein: 0,
                fat: 0,
                carbs: 0,
              ),
            ],
          ),
        ),
      );
      expect(find.text('記録がまだありません'), findsOneWidget);

      await tester.pumpWidget(
        wrapWithTheme(
          StackedPfcBarChart(
            entries: [
              PfcBarEntry(
                date: DateTime(2026, 4, 14),
                protein: 95,
                fat: 50,
                carbs: 220,
              ),
              PfcBarEntry(
                date: DateTime(2026, 4, 15),
                protein: 110,
                fat: 45,
                carbs: 200,
              ),
            ],
          ),
        ),
      );

      expect(find.text('P タンパク質'), findsOneWidget);
      expect(find.text('F 脂質'), findsOneWidget);
      expect(find.text('C 炭水化物'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(StackedPfcBarChart),
          matching: find.byType(CustomPaint),
        ),
        findsOneWidget,
      );
    });

    testWidgets('SimpleLineChart は空・1点・複数点いずれでも崩れずに描画できる', (
      WidgetTester tester,
    ) async {
      final start = DateTime(2026, 4, 9);
      final end = DateTime(2026, 4, 15);

      // 空
      await tester.pumpWidget(
        wrapWithTheme(
          SimpleLineChart(
            points: const [],
            startDate: start,
            endDate: end,
            lineColor: AppColors.carbs,
          ),
        ),
      );
      expect(find.text('記録がまだありません'), findsOneWidget);

      // 1点のみ
      await tester.pumpWidget(
        wrapWithTheme(
          SimpleLineChart(
            points: [LineChartPoint(date: DateTime(2026, 4, 15), value: 67.2)],
            startDate: start,
            endDate: end,
            lineColor: AppColors.carbs,
          ),
        ),
      );
      expect(find.byType(ChartEmptyState), findsNothing);
      expect(
        find.descendant(
          of: find.byType(SimpleLineChart),
          matching: find.byType(CustomPaint),
        ),
        findsOneWidget,
      );

      // 複数点
      await tester.pumpWidget(
        wrapWithTheme(
          SimpleLineChart(
            points: [
              LineChartPoint(date: DateTime(2026, 4, 10), value: 68.0),
              LineChartPoint(date: DateTime(2026, 4, 13), value: 67.5),
              LineChartPoint(date: DateTime(2026, 4, 15), value: 67.2),
            ],
            startDate: start,
            endDate: end,
            lineColor: AppColors.carbs,
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(SimpleLineChart),
          matching: find.byType(CustomPaint),
        ),
        findsOneWidget,
      );
    });
  });
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// 単系列棒グラフの1日分のデータ。
class BarChartEntry {
  final DateTime date;
  final double value;

  const BarChartEntry({
    required this.date,
    required this.value,
  });
}

/// PFC積み上げ棒グラフの1日分のデータ（単位: g）。
class PfcBarEntry {
  final DateTime date;
  final double protein;
  final double fat;
  final double carbs;

  const PfcBarEntry({
    required this.date,
    required this.protein,
    required this.fat,
    required this.carbs,
  });

  double get total => protein + fat + carbs;
}

/// 折れ線グラフの1データ点。
class LineChartPoint {
  final DateTime date;
  final double value;

  const LineChartPoint({
    required this.date,
    required this.value,
  });
}

/// 軸の日付ラベルを `M/D` 形式で整形する純粋関数。
String formatAxisDate(DateTime date) => '${date.month}/${date.day}';

/// 棒グラフのY軸最大値をキリの良い数値に切り上げる純粋関数。
///
/// 例: 1830 → 2000、120 → 150、0 → 100。
double calculateNiceMaxValue(double rawMax) {
  if (rawMax <= 0 || !rawMax.isFinite) {
    return 100;
  }

  // 10のべき乗で正規化し、1.0 / 1.5 / 2.0 / 2.5 / 3.0 / 4.0 / 5.0 / 6.0 / 8.0 / 10.0 に丸める
  final exponent = (math.log(rawMax) / math.ln10).floor();
  final magnitude = math.pow(10, exponent).toDouble();
  final normalized = rawMax / magnitude;

  const niceSteps = [1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0, 10.0];
  for (final step in niceSteps) {
    if (normalized <= step) {
      return step * magnitude;
    }
  }
  return 10.0 * magnitude;
}

/// 体重折れ線グラフ用のY軸範囲（最小値・最大値）を算出する純粋関数。
///
/// 体重は0始まりにすると変化が潰れてしまうため、データの上下に余白を持たせて
/// 0.5kg 刻みの見やすい範囲に揃える。
({double min, double max}) calculateNiceWeightRange(
  double minVal,
  double maxVal,
) {
  if (!minVal.isFinite || !maxVal.isFinite) {
    return (min: 50.0, max: 70.0);
  }

  final low = math.min(minVal, maxVal);
  final high = math.max(minVal, maxVal);
  final span = high - low;

  // 値が1点のみ、またはすべて同値の場合は前後1.0kgの幅を確保する
  if (span < 0.01) {
    final center = (low * 2).round() / 2.0;
    return (min: math.max(0.0, center - 1.0), max: center + 1.0);
  }

  final padding = math.max(0.5, span * 0.2);
  // 0.5刻みで下限は切り下げ、上限は切り上げる
  final niceMin = math.max(0.0, ((low - padding) * 2).floor() / 2.0);
  final niceMax = ((high + padding) * 2).ceil() / 2.0;
  if (niceMax <= niceMin) {
    return (min: niceMin, max: niceMin + 1.0);
  }
  return (min: niceMin, max: niceMax);
}

/// X軸のラベルが重ならないように表示対象インデックスを間引く純粋関数。
///
/// 7日表示は全日表示し、30日表示などは先頭と末尾を必ず含めて等間隔に間引く。
List<int> selectXAxisLabelIndices(int count, {int maxLabels = 7}) {
  if (count <= 0) {
    return const [];
  }
  if (count <= maxLabels) {
    return List<int>.generate(count, (index) => index);
  }

  // 30日表示では先頭・末尾を含めて5〜6個のラベルに収める
  final targetCount = math.min(maxLabels, 5);
  final step = (count - 1) / (targetCount - 1);
  final indices = <int>{};
  for (var i = 0; i < targetCount; i++) {
    indices.add((i * step).round().clamp(0, count - 1));
  }
  indices.add(0);
  indices.add(count - 1);
  final sorted = indices.toList()..sort();
  return sorted;
}

/// 記録がない期間にグラフ領域へ表示する共通の空状態ウィジェット。
class ChartEmptyState extends StatelessWidget {
  final String message;
  final IconData icon;
  final double height;

  const ChartEmptyState({
    super.key,
    this.message = '記録がまだありません',
    this.icon = Icons.bar_chart_rounded,
    this.height = 140,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 30,
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.65),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// 単系列の棒グラフウィジェット（カロリー推移・筋トレボリューム推移で使用）。
class SimpleBarChart extends StatelessWidget {
  final List<BarChartEntry> entries;
  final Color barColor;
  final String unitLabel;
  final double? averageLineValue;
  final String emptyMessage;
  final double height;
  final String Function(double value)? yAxisFormatter;

  const SimpleBarChart({
    super.key,
    required this.entries,
    required this.barColor,
    this.unitLabel = '',
    this.averageLineValue,
    this.emptyMessage = '記録がまだありません',
    this.height = 180,
    this.yAxisFormatter,
  });

  bool get _hasData => entries.any((entry) => entry.value > 0);

  @override
  Widget build(BuildContext context) {
    if (!_hasData) {
      return ChartEmptyState(
        message: emptyMessage,
        icon: Icons.bar_chart_rounded,
        height: 140,
      );
    }

    final theme = Theme.of(context);
    final labelStyle =
        theme.textTheme.labelSmall ??
        TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant);
    final gridColor = theme.colorScheme.outlineVariant.withValues(alpha: 0.55);

    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _SimpleBarChartPainter(
          entries: entries,
          barColor: barColor,
          unitLabel: unitLabel,
          averageLineValue: averageLineValue,
          gridColor: gridColor,
          labelStyle: labelStyle,
          yAxisFormatter: yAxisFormatter,
        ),
      ),
    );
  }
}

/// PFC（タンパク質・脂質・炭水化物）の積み上げ棒グラフウィジェット。
///
/// 栄養素の配色は [AppColors.protein] / [AppColors.fat] / [AppColors.carbs] で固定する。
class StackedPfcBarChart extends StatelessWidget {
  final List<PfcBarEntry> entries;
  final String emptyMessage;
  final double height;

  const StackedPfcBarChart({
    super.key,
    required this.entries,
    this.emptyMessage = '記録がまだありません',
    this.height = 180,
  });

  bool get _hasData => entries.any((entry) => entry.total > 0);

  @override
  Widget build(BuildContext context) {
    if (!_hasData) {
      return ChartEmptyState(
        message: emptyMessage,
        icon: Icons.pie_chart_outline_rounded,
        height: 140,
      );
    }

    final theme = Theme.of(context);
    final labelStyle =
        theme.textTheme.labelSmall ??
        TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant);
    final gridColor = theme.colorScheme.outlineVariant.withValues(alpha: 0.55);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // PFC固定色の凡例
        const Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            _ChartLegendDot(color: AppColors.protein, label: 'P タンパク質'),
            _ChartLegendDot(color: AppColors.fat, label: 'F 脂質'),
            _ChartLegendDot(color: AppColors.carbs, label: 'C 炭水化物'),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _StackedPfcBarChartPainter(
              entries: entries,
              gridColor: gridColor,
              labelStyle: labelStyle,
            ),
          ),
        ),
      ],
    );
  }
}

/// 折れ線グラフウィジェット（体重推移で使用）。
class SimpleLineChart extends StatelessWidget {
  final List<LineChartPoint> points;
  final DateTime startDate;
  final DateTime endDate;
  final Color lineColor;
  final String unitLabel;
  final String emptyMessage;
  final double height;
  final String Function(double value)? yAxisFormatter;

  const SimpleLineChart({
    super.key,
    required this.points,
    required this.startDate,
    required this.endDate,
    required this.lineColor,
    this.unitLabel = '',
    this.emptyMessage = '記録がまだありません',
    this.height = 180,
    this.yAxisFormatter,
  });

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return ChartEmptyState(
        message: emptyMessage,
        icon: Icons.show_chart_rounded,
        height: 140,
      );
    }

    final theme = Theme.of(context);
    final labelStyle =
        theme.textTheme.labelSmall ??
        TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant);
    final gridColor = theme.colorScheme.outlineVariant.withValues(alpha: 0.55);

    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _SimpleLineChartPainter(
          points: points,
          startDate: startDate,
          endDate: endDate,
          lineColor: lineColor,
          pointBorderColor: AppColors.cardSurface,
          unitLabel: unitLabel,
          gridColor: gridColor,
          labelStyle: labelStyle,
          yAxisFormatter: yAxisFormatter,
        ),
      ),
    );
  }
}

class _ChartLegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _ChartLegendDot({
    required this.color,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// CustomPainter 実装群
// ---------------------------------------------------------------------------

const double _kChartTopPadding = 12;
const double _kChartRightPadding = 10;
const double _kChartBottomPadding = 24;
const double _kChartLeftPadding = 48;

/// Y軸の3本（最小・中間・最大）のグリッド線と数値ラベルを描画する共通ヘルパー。
void _drawYAxisGridAndLabels({
  required Canvas canvas,
  required Rect plotRect,
  required double minY,
  required double maxY,
  required Color gridColor,
  required TextStyle labelStyle,
  required String Function(double value) formatter,
}) {
  final gridPaint = Paint()
    ..color = gridColor
    ..strokeWidth = 1;

  final midY = (minY + maxY) / 2;
  final levels = [
    (ratio: 0.0, value: maxY),
    (ratio: 0.5, value: midY),
    (ratio: 1.0, value: minY),
  ];

  for (final level in levels) {
    final y = plotRect.top + plotRect.height * level.ratio;
    canvas.drawLine(
      Offset(plotRect.left, y),
      Offset(plotRect.right, y),
      gridPaint,
    );

    final painter = TextPainter(
      text: TextSpan(text: formatter(level.value), style: labelStyle),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: _kChartLeftPadding - 6);

    painter.paint(
      canvas,
      Offset(
        plotRect.left - painter.width - 6,
        y - painter.height / 2,
      ),
    );
  }
}

/// X軸の指定位置に日付ラベルを描画する共通ヘルパー。
void _drawXAxisLabel({
  required Canvas canvas,
  required Rect plotRect,
  required double centerX,
  required String text,
  required TextStyle labelStyle,
  required double canvasWidth,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: labelStyle),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();

  // 左右端のラベルがキャンバスからはみ出さないように収める
  final dx = (centerX - painter.width / 2)
      .clamp(0.0, math.max(0.0, canvasWidth - painter.width))
      .toDouble();
  painter.paint(canvas, Offset(dx, plotRect.bottom + 6));
}

/// 破線の水平参照線を描画する共通ヘルパー（期間平均ライン用）。
void _drawDashedHorizontalLine({
  required Canvas canvas,
  required double startX,
  required double endX,
  required double y,
  required Color color,
}) {
  final paint = Paint()
    ..color = color
    ..strokeWidth = 1.5;

  const dashWidth = 5.0;
  const dashGap = 4.0;
  var x = startX;
  while (x < endX) {
    final nextX = math.min(x + dashWidth, endX);
    canvas.drawLine(Offset(x, y), Offset(nextX, y), paint);
    x += dashWidth + dashGap;
  }
}

String _defaultBarYAxisFormatter(double value) {
  if (value >= 10000) {
    return '${(value / 1000).toStringAsFixed(1)}k';
  }
  return value.round().toString();
}

class _SimpleBarChartPainter extends CustomPainter {
  final List<BarChartEntry> entries;
  final Color barColor;
  final String unitLabel;
  final double? averageLineValue;
  final Color gridColor;
  final TextStyle labelStyle;
  final String Function(double value)? yAxisFormatter;

  const _SimpleBarChartPainter({
    required this.entries,
    required this.barColor,
    required this.unitLabel,
    required this.averageLineValue,
    required this.gridColor,
    required this.labelStyle,
    required this.yAxisFormatter,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (entries.isEmpty || size.width <= 0 || size.height <= 0) {
      return;
    }

    final plotWidth = size.width - _kChartLeftPadding - _kChartRightPadding;
    final plotHeight = size.height - _kChartTopPadding - _kChartBottomPadding;
    if (plotWidth <= 0 || plotHeight <= 0) {
      return;
    }

    final plotRect = Rect.fromLTWH(
      _kChartLeftPadding,
      _kChartTopPadding,
      plotWidth,
      plotHeight,
    );

    final rawMax = entries.fold<double>(
      0.0,
      (prev, entry) => math.max(prev, entry.value),
    );
    final maxY = calculateNiceMaxValue(
      averageLineValue != null ? math.max(rawMax, averageLineValue!) : rawMax,
    );

    final formatter = yAxisFormatter ?? _defaultBarYAxisFormatter;

    _drawYAxisGridAndLabels(
      canvas: canvas,
      plotRect: plotRect,
      minY: 0,
      maxY: maxY,
      gridColor: gridColor,
      labelStyle: labelStyle,
      formatter: formatter,
    );

    // 棒の描画（データ数に応じて棒幅を自動調整する）
    final slotWidth = plotRect.width / entries.length;
    final barWidth = (slotWidth * (entries.length <= 7 ? 0.54 : 0.68)).clamp(
      3.0,
      28.0,
    );
    final radius = Radius.circular(entries.length <= 7 ? 6 : 3);
    final barPaint = Paint()..color = barColor;

    for (var i = 0; i < entries.length; i++) {
      final value = entries[i].value;
      if (value <= 0) {
        continue;
      }
      final ratio = (value / maxY).clamp(0.0, 1.0);
      final barHeight = math.max(2.0, plotRect.height * ratio);
      final centerX = plotRect.left + slotWidth * (i + 0.5);
      final rect = Rect.fromLTWH(
        centerX - barWidth / 2,
        plotRect.bottom - barHeight,
        barWidth,
        barHeight,
      );
      canvas.drawRRect(
        RRect.fromRectAndCorners(rect, topLeft: radius, topRight: radius),
        barPaint,
      );
    }

    // 期間平均の参照線（指定がある場合のみ）
    if (averageLineValue != null && averageLineValue! > 0) {
      final avgRatio = (averageLineValue! / maxY).clamp(0.0, 1.0);
      final avgY = plotRect.bottom - plotRect.height * avgRatio;
      _drawDashedHorizontalLine(
        canvas: canvas,
        startX: plotRect.left,
        endX: plotRect.right,
        y: avgY,
        color: barColor.withValues(alpha: 0.7),
      );
    }

    // X軸の日付ラベル
    final labelIndices = selectXAxisLabelIndices(entries.length);
    for (final index in labelIndices) {
      final centerX = plotRect.left + slotWidth * (index + 0.5);
      _drawXAxisLabel(
        canvas: canvas,
        plotRect: plotRect,
        centerX: centerX,
        text: formatAxisDate(entries[index].date),
        labelStyle: labelStyle,
        canvasWidth: size.width,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SimpleBarChartPainter oldDelegate) {
    if (oldDelegate.entries.length != entries.length ||
        oldDelegate.barColor != barColor ||
        oldDelegate.averageLineValue != averageLineValue ||
        oldDelegate.gridColor != gridColor) {
      return true;
    }
    for (var i = 0; i < entries.length; i++) {
      if (oldDelegate.entries[i].value != entries[i].value ||
          oldDelegate.entries[i].date != entries[i].date) {
        return true;
      }
    }
    return false;
  }
}

class _StackedPfcBarChartPainter extends CustomPainter {
  final List<PfcBarEntry> entries;
  final Color gridColor;
  final TextStyle labelStyle;

  const _StackedPfcBarChartPainter({
    required this.entries,
    required this.gridColor,
    required this.labelStyle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (entries.isEmpty || size.width <= 0 || size.height <= 0) {
      return;
    }

    final plotWidth = size.width - _kChartLeftPadding - _kChartRightPadding;
    final plotHeight = size.height - _kChartTopPadding - _kChartBottomPadding;
    if (plotWidth <= 0 || plotHeight <= 0) {
      return;
    }

    final plotRect = Rect.fromLTWH(
      _kChartLeftPadding,
      _kChartTopPadding,
      plotWidth,
      plotHeight,
    );

    final rawMax = entries.fold<double>(
      0.0,
      (prev, entry) => math.max(prev, entry.total),
    );
    final maxY = calculateNiceMaxValue(rawMax);

    _drawYAxisGridAndLabels(
      canvas: canvas,
      plotRect: plotRect,
      minY: 0,
      maxY: maxY,
      gridColor: gridColor,
      labelStyle: labelStyle,
      formatter: (value) => '${value.round()}g',
    );

    final slotWidth = plotRect.width / entries.length;
    final barWidth = (slotWidth * (entries.length <= 7 ? 0.54 : 0.68)).clamp(
      3.0,
      28.0,
    );
    final topRadius = Radius.circular(entries.length <= 7 ? 6 : 3);

    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      if (entry.total <= 0) {
        continue;
      }

      // 下から P → F → C の順に積み上げる
      final segments = <(double value, Color color)>[
        if (entry.protein > 0) (entry.protein, AppColors.protein),
        if (entry.fat > 0) (entry.fat, AppColors.fat),
        if (entry.carbs > 0) (entry.carbs, AppColors.carbs),
      ];

      final centerX = plotRect.left + slotWidth * (i + 0.5);
      final left = centerX - barWidth / 2;
      var currentBottom = plotRect.bottom;

      for (var s = 0; s < segments.length; s++) {
        final segment = segments[s];
        final isTopSegment = s == segments.length - 1;
        final segHeight = math.max(
          1.5,
          plotRect.height * (segment.$1 / maxY).clamp(0.0, 1.0),
        );
        final top = math.max(plotRect.top, currentBottom - segHeight);
        final rect = Rect.fromLTRB(left, top, left + barWidth, currentBottom);
        final paint = Paint()..color = segment.$2;

        if (isTopSegment) {
          canvas.drawRRect(
            RRect.fromRectAndCorners(
              rect,
              topLeft: topRadius,
              topRight: topRadius,
            ),
            paint,
          );
        } else {
          canvas.drawRect(rect, paint);
        }
        currentBottom = top;
      }
    }

    // X軸の日付ラベル
    final labelIndices = selectXAxisLabelIndices(entries.length);
    for (final index in labelIndices) {
      final centerX = plotRect.left + slotWidth * (index + 0.5);
      _drawXAxisLabel(
        canvas: canvas,
        plotRect: plotRect,
        centerX: centerX,
        text: formatAxisDate(entries[index].date),
        labelStyle: labelStyle,
        canvasWidth: size.width,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StackedPfcBarChartPainter oldDelegate) {
    if (oldDelegate.entries.length != entries.length ||
        oldDelegate.gridColor != gridColor) {
      return true;
    }
    for (var i = 0; i < entries.length; i++) {
      final a = oldDelegate.entries[i];
      final b = entries[i];
      if (a.date != b.date ||
          a.protein != b.protein ||
          a.fat != b.fat ||
          a.carbs != b.carbs) {
        return true;
      }
    }
    return false;
  }
}

class _SimpleLineChartPainter extends CustomPainter {
  final List<LineChartPoint> points;
  final DateTime startDate;
  final DateTime endDate;
  final Color lineColor;
  final Color pointBorderColor;
  final String unitLabel;
  final Color gridColor;
  final TextStyle labelStyle;
  final String Function(double value)? yAxisFormatter;

  const _SimpleLineChartPainter({
    required this.points,
    required this.startDate,
    required this.endDate,
    required this.lineColor,
    required this.pointBorderColor,
    required this.unitLabel,
    required this.gridColor,
    required this.labelStyle,
    required this.yAxisFormatter,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width <= 0 || size.height <= 0) {
      return;
    }

    final plotWidth = size.width - _kChartLeftPadding - _kChartRightPadding;
    final plotHeight = size.height - _kChartTopPadding - _kChartBottomPadding;
    if (plotWidth <= 0 || plotHeight <= 0) {
      return;
    }

    final plotRect = Rect.fromLTWH(
      _kChartLeftPadding,
      _kChartTopPadding,
      plotWidth,
      plotHeight,
    );

    var minVal = points.first.value;
    var maxVal = points.first.value;
    for (final point in points) {
      if (point.value < minVal) minVal = point.value;
      if (point.value > maxVal) maxVal = point.value;
    }

    final range = calculateNiceWeightRange(minVal, maxVal);
    final minY = range.min;
    final maxY = range.max;
    final ySpan = maxY - minY;

    final formatter = yAxisFormatter ?? (value) => value.toStringAsFixed(1);

    _drawYAxisGridAndLabels(
      canvas: canvas,
      plotRect: plotRect,
      minY: minY,
      maxY: maxY,
      gridColor: gridColor,
      labelStyle: labelStyle,
      formatter: formatter,
    );

    // 各データ点を期間 [startDate, endDate] 上の正確な日付位置にマッピングする
    final startDay = DateTime(startDate.year, startDate.month, startDate.day);
    final endDay = DateTime(endDate.year, endDate.month, endDate.day);
    final totalSpanDays = math.max(1, endDay.difference(startDay).inDays);

    // 左右端に少し余白を取り、点マーカーがグリッド端で切れないようにする
    const horizontalInset = 8.0;
    final usableWidth = math.max(1.0, plotRect.width - horizontalInset * 2);

    final offsets = points.map((point) {
      final pointDay = DateTime(
        point.date.year,
        point.date.month,
        point.date.day,
      );
      final dayOffset = pointDay
          .difference(startDay)
          .inDays
          .clamp(0, totalSpanDays);
      final xRatio = dayOffset / totalSpanDays;
      final x = plotRect.left + horizontalInset + usableWidth * xRatio;
      final yRatio = ((point.value - minY) / ySpan).clamp(0.0, 1.0);
      final y = plotRect.bottom - plotRect.height * yRatio;
      return Offset(x, y);
    }).toList();

    // 2点以上あれば薄いグラデーション塗り＋折れ線を描画する
    if (offsets.length >= 2) {
      final linePath = Path()..moveTo(offsets.first.dx, offsets.first.dy);
      for (var i = 1; i < offsets.length; i++) {
        linePath.lineTo(offsets[i].dx, offsets[i].dy);
      }

      final fillPath = Path.from(linePath)
        ..lineTo(offsets.last.dx, plotRect.bottom)
        ..lineTo(offsets.first.dx, plotRect.bottom)
        ..close();

      final fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            lineColor.withValues(alpha: 0.22),
            lineColor.withValues(alpha: 0.02),
          ],
        ).createShader(plotRect);
      canvas.drawPath(fillPath, fillPaint);

      final linePaint = Paint()
        ..color = lineColor
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      canvas.drawPath(linePath, linePaint);
    }

    // データ点マーカー（白枠＋テーマ色塗り）
    final outerPaint = Paint()..color = pointBorderColor;
    final innerPaint = Paint()..color = lineColor;
    final dotRadius = offsets.length <= 10 ? 4.5 : 3.2;

    for (final offset in offsets) {
      canvas.drawCircle(offset, dotRadius + 1.8, outerPaint);
      canvas.drawCircle(offset, dotRadius, innerPaint);
    }

    // X軸の日付ラベル（期間の開始・中間・終了など重ならない位置に表示）
    final totalDatesCount = totalSpanDays + 1;
    final labelIndices = selectXAxisLabelIndices(totalDatesCount);
    for (final dayIndex in labelIndices) {
      final date = DateTime(
        startDay.year,
        startDay.month,
        startDay.day + dayIndex,
      );
      final xRatio = dayIndex / totalSpanDays;
      final x = plotRect.left + horizontalInset + usableWidth * xRatio;
      _drawXAxisLabel(
        canvas: canvas,
        plotRect: plotRect,
        centerX: x,
        text: formatAxisDate(date),
        labelStyle: labelStyle,
        canvasWidth: size.width,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SimpleLineChartPainter oldDelegate) {
    if (oldDelegate.points.length != points.length ||
        oldDelegate.startDate != startDate ||
        oldDelegate.endDate != endDate ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.gridColor != gridColor) {
      return true;
    }
    for (var i = 0; i < points.length; i++) {
      if (oldDelegate.points[i].value != points[i].value ||
          oldDelegate.points[i].date != points[i].date) {
        return true;
      }
    }
    return false;
  }
}

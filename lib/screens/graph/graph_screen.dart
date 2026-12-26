import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/meal.dart';
import '../../models/weight_record.dart';
import '../../models/workout.dart';
import '../../services/health_service.dart';
import '../../services/meal_storage.dart';
import '../../services/stats_service.dart';
import '../../services/weight_storage.dart';
import '../../services/workout_calorie_estimator.dart';
import '../../services/workout_storage.dart';
import '../../widgets/charts.dart';

/// グラフ画面の表示期間（7日 / 30日）。
enum GraphPeriod {
  sevenDays(7, '7日'),
  thirtyDays(30, '30日');

  final int days;
  final String label;

  const GraphPeriod(this.days, this.label);
}

/// 食事・PFC・体重・筋トレの推移を一望できる健康ダッシュボード画面。
class GraphScreen extends StatefulWidget {
  /// テストから基準日時や各サービスを差し込めるようにする任意パラメータ。
  final DateTime? initialDate;
  final MealStorage? mealStorage;
  final WorkoutStorage? workoutStorage;
  final WeightStorage? weightStorage;
  final HealthService? healthService;

  const GraphScreen({
    super.key,
    this.initialDate,
    this.mealStorage,
    this.workoutStorage,
    this.weightStorage,
    this.healthService,
  });

  @override
  State<GraphScreen> createState() => _GraphScreenState();
}

class _GraphScreenState extends State<GraphScreen> {
  late final MealStorage _mealStorage;
  late final WorkoutStorage _workoutStorage;
  late final WeightStorage _weightStorage;
  late final HealthService _healthService;

  GraphPeriod _selectedPeriod = GraphPeriod.sevenDays;
  List<Meal> _meals = const [];
  List<Workout> _workouts = const [];
  List<WeightRecord> _manualWeights = const [];
  WeightRecord? _latestHealthWeight;

  DateTime get _now => widget.initialDate ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _mealStorage = widget.mealStorage ?? MealStorage();
    _workoutStorage = widget.workoutStorage ?? WorkoutStorage();
    _weightStorage = widget.weightStorage ?? WeightStorage();
    _healthService = widget.healthService ?? HealthService();
    _loadData();
  }

  Future<void> _loadData() async {
    final loadedMeals = await _mealStorage.loadMeals();
    final loadedWorkouts = await _workoutStorage.loadWorkouts();
    final loadedWeights = await _weightStorage.loadRecords();

    if (!mounted) {
      return;
    }

    // HomeScreen と同様にローカル保存分を先に描画し、ヘルス連携の待機で
    // 画面全体がローディング表示のまま固まらないようにする。
    setState(() {
      _meals = loadedMeals;
      _workouts = loadedWorkouts;
      _manualWeights = loadedWeights;
    });

    WeightRecord? latestHealthWeight;
    try {
      latestHealthWeight = await _healthService.getLatestWeight(now: _now);
    } catch (_) {
      latestHealthWeight = null;
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _latestHealthWeight = latestHealthWeight;
    });
  }

  void _selectPeriod(GraphPeriod period) {
    if (_selectedPeriod == period) {
      return;
    }
    setState(() {
      _selectedPeriod = period;
    });
  }

  @override
  Widget build(BuildContext context) {
    final days = _selectedPeriod.days;
    final dateRange = buildDateRange(_now, days);
    final dailyNutrition = aggregateDailyNutrition(
      meals: _meals,
      referenceDate: _now,
      days: days,
    );
    final resolvedBodyWeight = resolveBodyWeightForEstimation(
      manualRecords: _manualWeights,
      healthRecords: _latestHealthWeight != null
          ? [_latestHealthWeight!]
          : const [],
    );
    final dailyWorkouts = aggregateDailyWorkoutVolume(
      workouts: _workouts,
      referenceDate: _now,
      days: days,
      bodyWeightKg: resolvedBodyWeight.weightKg,
    );
    final weightTrend = buildWeightTrend(
      manualRecords: _manualWeights,
      latestHealthWeight: _latestHealthWeight,
      referenceDate: _now,
      days: days,
    );
    final averages = calculatePeriodAverages(
      dailyNutrition: dailyNutrition,
      dailyWorkouts: dailyWorkouts,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('グラフ'),
      ),
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildPeriodSelector(dateRange),
              const SizedBox(height: 16),
              _buildCaloriesCard(dailyNutrition, averages),
              const SizedBox(height: 14),
              _buildPfcCard(dailyNutrition, averages),
              const SizedBox(height: 14),
              _buildWeightCard(weightTrend, dateRange),
              const SizedBox(height: 14),
              _buildWorkoutVolumeCard(dailyWorkouts, averages),
            ],
          ),
        ),
      ),
    );
  }

  /// 7日 / 30日の期間切替バーと対象期間ラベル。
  Widget _buildPeriodSelector(List<DateTime> dateRange) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final rangeText = dateRange.isNotEmpty
        ? '${formatAxisDate(dateRange.first)} 〜 ${formatAxisDate(dateRange.last)}'
        : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: AppColors.cardSurface,
            borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          padding: const EdgeInsets.all(4),
          child: Row(
            children: GraphPeriod.values.map((period) {
              final isSelected = _selectedPeriod == period;
              return Expanded(
                child: GestureDetector(
                  key: Key('graph_period_${period.days}'),
                  onTap: () => _selectPeriod(period),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? colorScheme.primary
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      period.label,
                      style: textTheme.labelLarge?.copyWith(
                        color: isSelected
                            ? colorScheme.onPrimary
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        if (rangeText.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            '対象期間: $rangeText',
            textAlign: TextAlign.right,
            style: textTheme.bodySmall,
          ),
        ],
      ],
    );
  }

  /// a. カロリー推移カード（棒グラフ＋期間平均表示）。
  Widget _buildCaloriesCard(
    List<DailyNutritionStat> dailyNutrition,
    PeriodAverages averages,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final hasData = averages.recordedMealDays > 0;
    final entries = dailyNutrition
        .map((stat) => BarChartEntry(date: stat.date, value: stat.calories))
        .toList();

    return _DashboardChartCard(
      cardKey: const Key('graph_calories_card'),
      title: 'カロリー推移',
      icon: Icons.local_fire_department_rounded,
      accentColor: AppColors.calories,
      trailingBadge: hasData ? '記録 ${averages.recordedMealDays}日' : null,
      summary: hasData
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('期間平均 ', style: textTheme.bodySmall),
                Text(
                  '${_formatIntegerWithCommas(averages.averageCalories.round())} kcal/日',
                  key: const Key('graph_calories_average'),
                  style: textTheme.titleLarge?.copyWith(
                    color: AppColors.calories,
                  ),
                ),
              ],
            )
          : null,
      chart: SimpleBarChart(
        entries: entries,
        barColor: AppColors.calories,
        unitLabel: 'kcal',
        averageLineValue: hasData ? averages.averageCalories : null,
      ),
    );
  }

  /// b. PFC推移カード（固定色の積み上げ棒グラフ＋期間平均PFC表示）。
  Widget _buildPfcCard(
    List<DailyNutritionStat> dailyNutrition,
    PeriodAverages averages,
  ) {
    final hasData = averages.recordedMealDays > 0;
    final entries = dailyNutrition
        .map(
          (stat) => PfcBarEntry(
            date: stat.date,
            protein: stat.protein,
            fat: stat.fat,
            carbs: stat.carbs,
          ),
        )
        .toList();

    return _DashboardChartCard(
      cardKey: const Key('graph_pfc_card'),
      title: 'PFC推移',
      icon: Icons.pie_chart_rounded,
      accentColor: AppColors.seed,
      trailingBadge: hasData ? '日平均（g）' : null,
      summary: hasData
          ? Row(
              children: [
                Expanded(
                  child: _PfcAveragePill(
                    pillKey: const Key('graph_pfc_avg_protein'),
                    label: 'P タンパク質',
                    value: '${averages.averageProtein.toStringAsFixed(1)} g',
                    color: AppColors.protein,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _PfcAveragePill(
                    pillKey: const Key('graph_pfc_avg_fat'),
                    label: 'F 脂質',
                    value: '${averages.averageFat.toStringAsFixed(1)} g',
                    color: AppColors.fat,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _PfcAveragePill(
                    pillKey: const Key('graph_pfc_avg_carbs'),
                    label: 'C 炭水化物',
                    value: '${averages.averageCarbs.toStringAsFixed(1)} g',
                    color: AppColors.carbs,
                  ),
                ),
              ],
            )
          : null,
      chart: StackedPfcBarChart(entries: entries),
    );
  }

  /// c. 体重推移カード（折れ線グラフ＋最新値と期間内変化量）。
  Widget _buildWeightCard(WeightTrend trend, List<DateTime> dateRange) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final accentColor = colorScheme.primary;

    final latest = trend.latest;
    final change = trend.weightChangeKg;
    final bodyFat = trend.latestBodyFatPercent;

    final points = trend.points
        .map((point) => LineChartPoint(date: point.date, value: point.weightKg))
        .toList();

    final startDate = dateRange.isNotEmpty ? dateRange.first : dateOnly(_now);
    final endDate = dateRange.isNotEmpty ? dateRange.last : dateOnly(_now);

    return _DashboardChartCard(
      cardKey: const Key('graph_weight_card'),
      title: '体重推移',
      icon: Icons.monitor_weight_rounded,
      accentColor: accentColor,
      trailingBadge: latest?.source.label,
      summary: latest != null
          ? Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('最新 ', style: textTheme.bodySmall),
                    Text(
                      '${latest.weightKg.toStringAsFixed(1)} kg',
                      key: const Key('graph_weight_latest'),
                      style: textTheme.titleLarge?.copyWith(
                        color: accentColor,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    change != null
                        ? '期間変化 ${_formatSignedWeight(change)}'
                        : '期間変化 --',
                    key: const Key('graph_weight_change'),
                    style: textTheme.labelMedium?.copyWith(
                      color: accentColor,
                    ),
                  ),
                ),
                if (bodyFat != null)
                  Text(
                    '体脂肪率 ${bodyFat.toStringAsFixed(1)}%',
                    key: const Key('graph_body_fat_latest'),
                    style: textTheme.bodySmall,
                  ),
              ],
            )
          : null,
      chart: SimpleLineChart(
        points: points,
        startDate: startDate,
        endDate: endDate,
        lineColor: accentColor,
        unitLabel: 'kg',
      ),
    );
  }

  /// d. 筋トレボリューム推移カード（棒グラフ＋期間平均・合計表示）。
  Widget _buildWorkoutVolumeCard(
    List<DailyWorkoutStat> dailyWorkouts,
    PeriodAverages averages,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final hasData = averages.recordedWorkoutDays > 0;
    final entries = dailyWorkouts
        .map(
          (stat) => BarChartEntry(date: stat.date, value: stat.totalVolume),
        )
        .toList();

    return _DashboardChartCard(
      cardKey: const Key('graph_workout_card'),
      title: '筋トレボリューム推移',
      icon: Icons.fitness_center_rounded,
      accentColor: AppColors.expBar,
      trailingBadge: hasData ? '実施 ${averages.recordedWorkoutDays}日' : null,
      summary: hasData
          ? Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('期間平均 ', style: textTheme.bodySmall),
                    Text(
                      '${_formatIntegerWithCommas(averages.averageWorkoutVolume.round())} kg/実施日',
                      key: const Key('graph_workout_average'),
                      style: textTheme.titleLarge?.copyWith(
                        color: AppColors.expBar,
                      ),
                    ),
                  ],
                ),
                Text(
                  '合計 ${_formatIntegerWithCommas(averages.totalWorkoutVolume.round())} kg',
                  style: textTheme.bodySmall,
                ),
              ],
            )
          : null,
      chart: SimpleBarChart(
        entries: entries,
        barColor: AppColors.expBar,
        unitLabel: 'kg',
        averageLineValue: hasData ? averages.averageWorkoutVolume : null,
      ),
    );
  }
}

/// ダッシュボード各グラフ共通の白カード枠（角丸20、テーマ統一）。
class _DashboardChartCard extends StatelessWidget {
  final Key cardKey;
  final String title;
  final IconData icon;
  final Color accentColor;
  final String? trailingBadge;
  final Widget? summary;
  final Widget chart;

  const _DashboardChartCard({
    required this.cardKey,
    required this.title,
    required this.icon,
    required this.accentColor,
    this.trailingBadge,
    this.summary,
    required this.chart,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Card(
      key: cardKey,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 19, color: accentColor),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(title, style: textTheme.titleMedium),
                ),
                if (trailingBadge != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      trailingBadge!,
                      style: textTheme.labelSmall?.copyWith(
                        color: accentColor,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
            if (summary != null) ...[
              const SizedBox(height: 12),
              summary!,
            ],
            const SizedBox(height: 12),
            chart,
          ],
        ),
      ),
    );
  }
}

/// PFCそれぞれの期間平均値を固定色で表示するミニバッジ。
class _PfcAveragePill extends StatelessWidget {
  final Key pillKey;
  final String label;
  final String value;
  final Color color;

  const _PfcAveragePill({
    required this.pillKey,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      key: pillKey,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.bold,
            ),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: textTheme.titleSmall?.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}

/// 整数に3桁区切りのカンマを付与する（例: 1850 → "1,850"）。
String _formatIntegerWithCommas(int value) {
  final negative = value < 0;
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final remaining = digits.length - i;
    if (i > 0 && remaining % 3 == 0) {
      buffer.write(',');
    }
    buffer.write(digits[i]);
  }
  return negative ? '-${buffer.toString()}' : buffer.toString();
}

/// 体重変化量を符号付きで整形する（例: -1.1 → "-1.1 kg"、+0.4 → "+0.4 kg"、0 → "±0.0 kg"）。
String _formatSignedWeight(double diffKg) {
  if (diffKg.abs() < 0.05) {
    return '±0.0 kg';
  }
  final sign = diffKg > 0 ? '+' : '-';
  return '$sign${diffKg.abs().toStringAsFixed(1)} kg';
}

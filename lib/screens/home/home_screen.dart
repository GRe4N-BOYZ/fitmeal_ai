import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/meal.dart';
import '../../models/pet.dart';
import '../../models/weight_record.dart';
import '../../models/workout.dart';
import '../../services/health_service.dart';
import '../../services/meal_storage.dart';
import '../../services/pet_growth.dart';
import '../../services/pet_speech.dart';
import '../../services/pet_storage.dart';
import '../../services/weight_storage.dart';
import '../../services/workout_calorie_estimator.dart';
import '../../services/workout_storage.dart';
import '../../widgets/meal_card.dart';
import '../../widgets/pet_character.dart';
import '../../widgets/stat_card.dart';

class HomeScreen extends StatefulWidget {
  // テストから基準日時やサービスを差し込めるようにする任意パラメータ
  final DateTime? initialDate;
  final HealthService? healthService;
  final WeightStorage? weightStorage;

  // タブ復帰時に直前のレベルと比較してレベルアップ演出を出すための任意パラメータ
  final int? previousLevel;
  final ValueChanged<int>? onPetLevelLoaded;

  const HomeScreen({
    super.key,
    this.initialDate,
    this.healthService,
    this.weightStorage,
    this.previousLevel,
    this.onPetLevelLoaded,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final PetStorage petStorage = PetStorage();
  final MealStorage mealStorage = MealStorage();
  final WorkoutStorage workoutStorage = WorkoutStorage();
  late final HealthService healthService;
  late final WeightStorage weightStorage;

  PetState petState = const PetState();
  NutritionSummary todaySummary = const NutritionSummary();
  List<Meal> todayMeals = const [];
  List<Workout> todayWorkouts = const [];
  int todayPlannedWorkoutCount = 0;
  int todayDoneWorkoutCount = 0;
  Set<DateTime> recordedDates = const {};
  List<WeightRecord> manualWeightRecords = const [];
  HealthSnapshot healthSnapshot = const HealthSnapshot();

  bool _hasLoadedOnce = false;
  bool _isSyncingHealth = false;
  int _levelUpTrigger = 0;

  DateTime get _now => widget.initialDate ?? DateTime.now();
  DateTime get _today => dateOnly(_now);

  @override
  void initState() {
    super.initState();
    healthService = widget.healthService ?? HealthService();
    weightStorage = widget.weightStorage ?? WeightStorage();
    _loadHomeData();
  }

  Future<void> _loadHomeData() async {
    final loadedPet = await petStorage.loadPetState();
    final loadedMeals = await mealStorage.loadMeals();
    final loadedWorkouts = await workoutStorage.loadWorkouts();
    final loadedWeights = await weightStorage.loadRecords();
    final loadedHealth = await healthService.fetchTodaySnapshot(now: _now);

    // 起動時・ホーム表示時に空いた日数分の衰退を反映する。
    // ここで保存まで上書きすると同日に何度もホームを開いたときに二重衰退するため、
    // 表示上の計算のみ行い、実際の保存更新は記録時にまとめて行う。
    final decayed = applyDecay(loadedPet, _today);

    final filteredTodayMeals = filterMealsByDate(loadedMeals, _today);
    var summary = const NutritionSummary();
    for (final meal in filteredTodayMeals) {
      summary = summary.add(meal);
    }

    final todayWorkoutsList = filterWorkoutsByDate(loadedWorkouts, _today);
    final plannedWorkoutCount = todayWorkoutsList
        .where((workout) => workout.isPlanned)
        .length;
    final doneWorkoutCount = todayWorkoutsList
        .where((workout) => workout.isDone)
        .length;

    // 連続記録日数と揃え、食事だけでなく実績のある筋トレ日も記録日としてカレンダーに表示する
    final allRecordedDates = {
      ...loadedMeals.map((meal) => dateOnly(meal.date)),
      ...loadedWorkouts
          .where((workout) => workout.isDone)
          .map((workout) => dateOnly(workout.date)),
    };

    if (!mounted) {
      return;
    }

    // 初回ロード時は親から渡された直前レベル、再読み込み時は画面上の前回レベルと比較する
    final baselineLevel = _hasLoadedOnce
        ? petState.level
        : widget.previousLevel;
    final didLevelUp = baselineLevel != null && decayed.level > baselineLevel;

    setState(() {
      petState = decayed;
      todaySummary = summary;
      todayMeals = filteredTodayMeals;
      todayWorkouts = todayWorkoutsList;
      todayPlannedWorkoutCount = plannedWorkoutCount;
      todayDoneWorkoutCount = doneWorkoutCount;
      recordedDates = allRecordedDates;
      manualWeightRecords = loadedWeights;
      healthSnapshot = loadedHealth;
      _hasLoadedOnce = true;
      if (didLevelUp) {
        _levelUpTrigger += 1;
      }
    });

    widget.onPetLevelLoaded?.call(decayed.level);
  }

  /// ヘルスコネクトの読み取り権限をリクエストしてデータを再取得する。
  Future<void> _requestHealthConnectSync() async {
    if (_isSyncingHealth) {
      return;
    }
    setState(() {
      _isSyncingHealth = true;
    });

    final granted = await healthService.requestPermissions();
    await _loadHomeData();

    if (!mounted) {
      return;
    }
    setState(() {
      _isSyncingHealth = false;
    });

    if (!granted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ヘルスコネクトと連携できませんでした。端末の対応状況や権限をご確認ください。'),
        ),
      );
    }
  }

  /// 体重（必須）と体脂肪率（任意）の手入力ダイアログを開く。
  Future<void> _showWeightInputDialog() async {
    final savedRecord = await showDialog<WeightRecord>(
      context: context,
      builder: (_) => _WeightInputDialog(recordedAt: _now),
    );

    if (savedRecord == null) {
      return;
    }

    final updatedRecords = await weightStorage.addRecord(savedRecord);
    if (!mounted) {
      return;
    }
    setState(() {
      manualWeightRecords = updatedRecords;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    final requiredExp = expToNextLevel(petState.level);
    final expProgress = (petState.exp / requiredExp).clamp(0.0, 1.0);
    final petMood = resolvePetMood(petState, _today);
    final speech = generatePetSpeech(
      petState: petState,
      todaySummary: todaySummary,
      now: _now,
      todayMealCount: todayMeals.length,
      todayPlannedWorkoutCount: todayPlannedWorkoutCount,
      todayDoneWorkoutCount: todayDoneWorkoutCount,
    );

    final weightSummary = resolveWeightSummary(
      manualRecords: manualWeightRecords,
      healthRecords: healthSnapshot.recentWeights,
    );

    final resolvedBodyWeight = resolveBodyWeightForEstimation(
      manualRecords: manualWeightRecords,
      healthRecords: healthSnapshot.recentWeights,
    );
    final workoutCalorieSummary = estimateDailyWorkoutCalories(
      todayWorkouts,
      bodyWeight: resolvedBodyWeight,
    );
    final burnedResolution = resolveDailyBurnedCalories(
      healthBurnedCalories: healthSnapshot.todayCaloriesBurned,
      workoutEstimate: workoutCalorieSummary,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text("FitMeal AI"),
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 育成キャラセクション（中央揃え）
              Column(
                children: [
                  // 状態・栄養に応じたセリフ吹き出し
                  _SpeechBubble(text: speech),

                  const SizedBox(height: 6),

                  // 育成キャラクター表示（成長タイプ・レベル・コンディション・アニメーション）
                  PetCharacter(
                    growthType: petState.growthType,
                    level: petState.level,
                    mood: petMood,
                    levelUpTrigger: _levelUpTrigger,
                  ),

                  const SizedBox(height: 12),

                  // レベル（テーマの数値強調スタイルを適用）
                  Text(
                    "Lv.${petState.level}",
                    style: textTheme.headlineMedium?.copyWith(
                      color: colorScheme.primary,
                    ),
                  ),

                  const SizedBox(height: 4),

                  // 成長タイプ
                  Text(
                    "成長タイプ：${petState.growthType.label}",
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),

                  const SizedBox(height: 8),

                  // 連続記録日数
                  Container(
                    key: const Key('home_streak_badge'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: petState.streakDays > 0
                          ? AppColors.calories.withValues(alpha: 0.12)
                          : colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.local_fire_department_rounded,
                          size: 16,
                          color: petState.streakDays > 0
                              ? AppColors.calories
                              : colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          "連続記録 ${petState.streakDays}日",
                          style: textTheme.labelMedium?.copyWith(
                            color: petState.streakDays > 0
                                ? AppColors.calories
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // 経験値の進捗バー（固定の経験値バーカラーを使用）
                  SizedBox(
                    width: 220,
                    child: Column(
                      children: [
                        LinearProgressIndicator(
                          value: expProgress,
                          minHeight: 10,
                          borderRadius: BorderRadius.circular(8),
                          color: AppColors.expBar,
                          backgroundColor: AppColors.expBar.withValues(
                            alpha: 0.18,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          "EXP ${petState.exp} / $requiredExp",
                          style: textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 20),

              // 育成パラメータ3本バー（筋肉・スタミナ・バランス）
              _ParametersCard(petState: petState),

              const SizedBox(height: 14),

              // 週間カレンダー（直近7日の食事・筋トレ記録状況）
              _WeeklyCalendarCard(
                today: _today,
                recordedDates: recordedDates,
              ),

              const SizedBox(height: 14),

              // 今日の食事（実データ反映）
              MealCard(todayMeals: todayMeals),

              // 摂取カロリーと消費カロリーの収支（Health Connect実測 または 運動推定がある場合に表示）
              if (burnedResolution.hasBurnedCalories) ...[
                const SizedBox(height: 14),
                _CalorieBalanceCard(
                  intakeCalories: todaySummary.calories,
                  burnedCalories: burnedResolution.displayBurnedCalories!,
                  isEstimatedOnly: burnedResolution.isEstimatedOnly,
                  workoutEstimatedCalories:
                      burnedResolution.workoutEstimatedCalories,
                  bodyWeightNote: burnedResolution.bodyWeight.noteLabel,
                  estimateSourceLabel: burnedResolution.estimateSourceLabel,
                ),
              ],

              const SizedBox(height: 18),

              // ヘルスデータ見出し + ヘルスコネクト連携ボタン
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'からだ・活動データ',
                    style: textTheme.titleMedium,
                  ),
                  TextButton.icon(
                    key: const Key('health_connect_sync_button'),
                    onPressed: _isSyncingHealth
                        ? null
                        : _requestHealthConnectSync,
                    icon: Icon(
                      healthSnapshot.hasPermission
                          ? Icons.sync_rounded
                          : Icons.link_rounded,
                      size: 18,
                    ),
                    label: Text(
                      healthSnapshot.hasPermission ? '同期更新' : 'ヘルスコネクト連携',
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 8),

              // 体重カード（自動同期と手入力のうち新しい方を表示、タップで手入力）
              _buildWeightCard(weightSummary, colorScheme),

              const SizedBox(height: 12),

              // 歩数カード
              StatCard(
                key: const Key('home_steps_card'),
                title: '今日の歩数',
                value: healthSnapshot.todaySteps != null
                    ? '${_formatIntegerWithCommas(healthSnapshot.todaySteps!)} 歩'
                    : '未連携',
                icon: Icons.directions_walk_rounded,
                accentColor: AppColors.carbs,
                subtitle: healthSnapshot.todaySteps != null
                    ? 'ヘルスコネクトから取得'
                    : 'ヘルスコネクト連携で自動表示',
                isUnlinked: healthSnapshot.todaySteps == null,
              ),

              const SizedBox(height: 12),

              // 睡眠カード
              StatCard(
                key: const Key('home_sleep_card'),
                title: '睡眠',
                value: healthSnapshot.recentSleep != null
                    ? _formatSleepDuration(healthSnapshot.recentSleep!)
                    : '未連携',
                icon: Icons.bedtime_rounded,
                accentColor: AppColors.fat,
                subtitle: healthSnapshot.recentSleep != null
                    ? '直近24時間の睡眠時間'
                    : 'ヘルスコネクト連携で自動表示',
                isUnlinked: healthSnapshot.recentSleep == null,
              ),

              const SizedBox(height: 12),

              // 消費カロリーカード（Health Connect 未連携でも運動実績があれば推定値を表示）
              StatCard(
                key: const Key('home_burned_calories_card'),
                title: '消費カロリー',
                value: burnedResolution.hasBurnedCalories
                    ? (burnedResolution.isEstimatedOnly
                          ? '約 ${_formatIntegerWithCommas(burnedResolution.displayBurnedCalories!.round())} kcal'
                          : '${_formatIntegerWithCommas(burnedResolution.displayBurnedCalories!.round())} kcal')
                    : '未連携',
                icon: Icons.local_fire_department_rounded,
                accentColor: AppColors.calories,
                badgeText: burnedResolution.isEstimatedOnly ? '推定' : null,
                subtitle: burnedResolution.hasBurnedCalories
                    ? (burnedResolution.isEstimatedOnly
                          ? '${burnedResolution.estimateSourceLabel}から推定（${burnedResolution.bodyWeight.noteLabel}）'
                          : (burnedResolution.hasWorkoutEstimate
                                ? '今日の消費エネルギー（うち${burnedResolution.estimateSourceLabel}推定 約${_formatIntegerWithCommas(burnedResolution.workoutEstimatedCalories.round())} kcal）'
                                : '今日の消費エネルギー'))
                    : 'ヘルスコネクト連携で自動表示',
                isUnlinked: !burnedResolution.hasBurnedCalories,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWeightCard(WeightSummary? summary, ColorScheme colorScheme) {
    if (summary == null) {
      return StatCard(
        key: const Key('home_weight_card'),
        title: '今日の体重',
        value: '未連携',
        icon: Icons.monitor_weight_rounded,
        accentColor: colorScheme.primary,
        subtitle: 'タップして体重を手入力',
        isUnlinked: true,
        onTap: _showWeightInputDialog,
      );
    }

    final subtitleParts = <String>[];
    if (summary.diffFromPreviousKg != null) {
      subtitleParts.add(_formatWeightDiff(summary.diffFromPreviousKg!));
    } else {
      subtitleParts.add('前回記録なし');
    }

    final bodyFat = summary.latest.bodyFatPercent;
    if (bodyFat != null) {
      subtitleParts.add('体脂肪率 ${bodyFat.toStringAsFixed(1)}%');
    }

    return StatCard(
      key: const Key('home_weight_card'),
      title: '今日の体重',
      value: '${summary.latest.weightKg.toStringAsFixed(1)} kg',
      icon: Icons.monitor_weight_rounded,
      accentColor: colorScheme.primary,
      badgeText: summary.latest.source.label,
      subtitle: subtitleParts.join('・'),
      onTap: _showWeightInputDialog,
    );
  }
}

/// 育成キャラの3パラメータ（筋肉・スタミナ・バランス）を色バーで表示するカード。
class _ParametersCard extends StatelessWidget {
  final PetState petState;

  const _ParametersCard({required this.petState});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    // パラメータは上限なく伸びるため、最小基準 10.0 と最大値のうち大きい方を
    // 100% として3項目のバランスが一目で分かるようにスケーリングする。
    final maxScale = math.max(
      10.0,
      math.max(
        petState.muscle,
        math.max(petState.stamina, petState.balance),
      ),
    );

    return Card(
      key: const Key('home_parameters_card'),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppColors.cardSurface,
              AppColors.seed.withValues(alpha: 0.06),
            ],
          ),
        ),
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
                    color: AppColors.seed.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.auto_graph_rounded,
                    size: 19,
                    color: AppColors.seed,
                  ),
                ),
                const SizedBox(width: 10),
                Text('育成パラメータ', style: textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 14),
            _ParameterBarRow(
              barKey: const Key('param_bar_muscle'),
              label: '筋肉',
              icon: Icons.fitness_center_rounded,
              value: petState.muscle,
              ratio: (petState.muscle / maxScale).clamp(0.06, 1.0),
              color: AppColors.protein,
            ),
            const SizedBox(height: 10),
            _ParameterBarRow(
              barKey: const Key('param_bar_stamina'),
              label: 'スタミナ',
              icon: Icons.directions_run_rounded,
              value: petState.stamina,
              ratio: (petState.stamina / maxScale).clamp(0.06, 1.0),
              color: AppColors.carbs,
            ),
            const SizedBox(height: 10),
            _ParameterBarRow(
              barKey: const Key('param_bar_balance'),
              label: 'バランス',
              icon: Icons.balance_rounded,
              value: petState.balance,
              ratio: (petState.balance / maxScale).clamp(0.06, 1.0),
              color: AppColors.expBar,
            ),
          ],
        ),
      ),
    );
  }
}

class _ParameterBarRow extends StatelessWidget {
  final Key barKey;
  final String label;
  final IconData icon;
  final double value;
  final double ratio;
  final Color color;

  const _ParameterBarRow({
    required this.barKey,
    required this.label,
    required this.icon,
    required this.value,
    required this.ratio,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Row(
      children: [
        Icon(icon, size: 17, color: color),
        const SizedBox(width: 6),
        SizedBox(
          width: 68,
          child: Text(
            label,
            style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          child: Container(
            key: barKey,
            height: 10,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(999),
            ),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: ratio,
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      color.withValues(alpha: 0.78),
                      color,
                    ],
                  ),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 42,
          child: Text(
            value.toStringAsFixed(1),
            textAlign: TextAlign.right,
            style: textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

/// 直近7日間の食事記録の有無をひと目で確認できる週間カレンダーカード。
class _WeeklyCalendarCard extends StatelessWidget {
  final DateTime today;
  final Set<DateTime> recordedDates;

  const _WeeklyCalendarCard({
    required this.today,
    required this.recordedDates,
  });

  static const List<String> _weekdays = ['月', '火', '水', '木', '金', '土', '日'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    // 今日を含めた直近7日間（6日前〜今日）を生成する
    final days = List<DateTime>.generate(
      7,
      (index) => DateTime(today.year, today.month, today.day - (6 - index)),
    );
    final recordedCount = days
        .where((day) => recordedDates.contains(dateOnly(day)))
        .length;

    return Card(
      key: const Key('home_weekly_calendar_card'),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppColors.cardSurface,
              AppColors.expBar.withValues(alpha: 0.07),
            ],
          ),
        ),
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
                    color: AppColors.expBar.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.calendar_month_rounded,
                    size: 19,
                    color: AppColors.expBar,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('直近7日の記録', style: textTheme.titleMedium),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.expBar.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$recordedCount / 7日',
                    style: textTheme.labelMedium?.copyWith(
                      color: AppColors.expBar,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: days.map((day) {
                final normalized = dateOnly(day);
                final isRecorded = recordedDates.contains(normalized);
                final isToday = isSameDate(normalized, today);
                final dateId =
                    '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

                return Expanded(
                  child: Column(
                    key: Key('weekly_day_$dateId'),
                    children: [
                      Text(
                        _weekdays[day.weekday - 1],
                        style: textTheme.labelSmall?.copyWith(
                          color: isToday
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                          fontWeight: isToday
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        key: Key(
                          isRecorded
                              ? 'weekly_day_recorded_$dateId'
                              : 'weekly_day_empty_$dateId',
                        ),
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isRecorded
                              ? AppColors.expBar
                              : (isToday
                                    ? colorScheme.primaryContainer.withValues(
                                        alpha: 0.5,
                                      )
                                    : colorScheme.surfaceContainerHighest
                                          .withValues(alpha: 0.55)),
                          border: isToday
                              ? Border.all(
                                  color: colorScheme.primary,
                                  width: 2,
                                )
                              : null,
                        ),
                        alignment: Alignment.center,
                        child: isRecorded
                            ? const Icon(
                                Icons.check_rounded,
                                size: 18,
                                color: Colors.white,
                              )
                            : Text(
                                '${day.day}',
                                style: textTheme.labelMedium?.copyWith(
                                  color: isToday
                                      ? colorScheme.primary
                                      : colorScheme.onSurfaceVariant,
                                ),
                              ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${day.day}日',
                        style: textTheme.labelSmall?.copyWith(
                          color: isToday
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                          fontWeight: isToday
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}

/// 摂取カロリーと消費カロリーの収支を表示するカード（消費カロリー取得または運動推定時に表示）。
class _CalorieBalanceCard extends StatelessWidget {
  final double intakeCalories;
  final double burnedCalories;
  final bool isEstimatedOnly;
  final double workoutEstimatedCalories;
  final String bodyWeightNote;
  final String estimateSourceLabel;

  const _CalorieBalanceCard({
    required this.intakeCalories,
    required this.burnedCalories,
    this.isEstimatedOnly = false,
    this.workoutEstimatedCalories = 0.0,
    this.bodyWeightNote = '',
    this.estimateSourceLabel = '筋トレ',
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final intake = intakeCalories.round();
    final burned = burnedCalories.round();
    final balance = intake - burned;
    final balanceText = balance == 0
        ? '±0 kcal'
        : (balance > 0
              ? '+${_formatIntegerWithCommas(balance)} kcal'
              : '${_formatIntegerWithCommas(balance)} kcal');
    final balanceColor = balance <= 0 ? AppColors.expBar : AppColors.calories;

    final maxValue = math.max(1, math.max(intake, burned));
    final intakeRatio = (intake / maxValue).clamp(0.0, 1.0);
    final burnedRatio = (burned / maxValue).clamp(0.0, 1.0);

    return Card(
      key: const Key('home_calorie_balance_card'),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppColors.cardSurface,
              balanceColor.withValues(alpha: 0.08),
            ],
          ),
        ),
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
                    color: balanceColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.compare_arrows_rounded,
                    size: 20,
                    color: balanceColor,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text('カロリー収支', style: textTheme.titleMedium),
                      ),
                      if (isEstimatedOnly) ...[
                        const SizedBox(width: 6),
                        Container(
                          key: const Key('calorie_balance_estimated_badge'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.calories.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '推定',
                            style: textTheme.labelSmall?.copyWith(
                              color: AppColors.calories,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Text(
                  balanceText,
                  key: const Key('calorie_balance_diff'),
                  style: textTheme.titleLarge?.copyWith(color: balanceColor),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _CalorieRatioRow(
              label: '摂取',
              kcalText: '${_formatIntegerWithCommas(intake)} kcal',
              ratio: intakeRatio,
              color: AppColors.calories,
            ),
            const SizedBox(height: 8),
            _CalorieRatioRow(
              label: '消費',
              kcalText: isEstimatedOnly
                  ? '約 ${_formatIntegerWithCommas(burned)} kcal'
                  : '${_formatIntegerWithCommas(burned)} kcal',
              ratio: burnedRatio,
              color: AppColors.carbs,
            ),
            if (isEstimatedOnly) ...[
              const SizedBox(height: 8),
              Text(
                '※消費は$estimateSourceLabelからの推定値（$bodyWeightNote）です',
                key: const Key('calorie_balance_estimate_note'),
                style: textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ] else if (workoutEstimatedCalories > 0) ...[
              const SizedBox(height: 8),
              Text(
                'うち$estimateSourceLabel推定 約 ${_formatIntegerWithCommas(workoutEstimatedCalories.round())} kcal（$bodyWeightNote）',
                key: const Key('calorie_balance_workout_breakdown'),
                style: textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CalorieRatioRow extends StatelessWidget {
  final String label;
  final String kcalText;
  final double ratio;
  final Color color;

  const _CalorieRatioRow({
    required this.label,
    required this.kcalText,
    required this.ratio,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Row(
      children: [
        SizedBox(
          width: 40,
          child: Text(
            label,
            style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(
          child: Container(
            height: 8,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(999),
            ),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: ratio,
              child: Container(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 82,
          child: Text(
            kcalText,
            textAlign: TextAlign.right,
            style: textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

/// キャラの上に表示するセリフ吹き出し。
class _SpeechBubble extends StatelessWidget {
  final String text;

  const _SpeechBubble({required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final borderColor = colorScheme.outlineVariant.withValues(alpha: 0.8);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          key: const Key('pet_speech_bubble'),
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.cardSurface,
            borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
            border: Border.all(color: borderColor),
            boxShadow: [
              BoxShadow(
                color: colorScheme.shadow.withValues(alpha: 0.06),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        // 吹き出し下部の三角しっぽ（キャラの方向を指す）
        CustomPaint(
          size: const Size(16, 8),
          painter: _SpeechTailPainter(
            fillColor: AppColors.cardSurface,
            borderColor: borderColor,
          ),
        ),
      ],
    );
  }
}

class _SpeechTailPainter extends CustomPainter {
  final Color fillColor;
  final Color borderColor;

  const _SpeechTailPainter({
    required this.fillColor,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final fillPath = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0)
      ..close();

    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;
    canvas.drawPath(fillPath, fillPaint);

    // 上辺は吹き出し本体とつながるため、左右の斜辺だけ枠線を引く
    final borderPath = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0);
    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawPath(borderPath, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _SpeechTailPainter oldDelegate) {
    return oldDelegate.fillColor != fillColor ||
        oldDelegate.borderColor != borderColor;
  }
}

/// 体重（必須）と体脂肪率（任意）を入力するダイアログ。
///
/// Dialog の閉じるアニメーション中に TextEditingController が破棄されないよう、
/// 専用の StatefulWidget 側でコントローラのライフサイクルを管理する。
class _WeightInputDialog extends StatefulWidget {
  final DateTime recordedAt;

  const _WeightInputDialog({required this.recordedAt});

  @override
  State<_WeightInputDialog> createState() => _WeightInputDialogState();
}

class _WeightInputDialogState extends State<_WeightInputDialog> {
  final TextEditingController _weightController = TextEditingController();
  final TextEditingController _bodyFatController = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _weightController.dispose();
    _bodyFatController.dispose();
    super.dispose();
  }

  void _submit() {
    final parsedWeight = double.tryParse(_weightController.text.trim());
    if (parsedWeight == null || parsedWeight <= 0 || parsedWeight > 500) {
      setState(() {
        _errorText = '体重は 0 より大きい数値で入力してください';
      });
      return;
    }

    final rawBodyFat = _bodyFatController.text.trim();
    double? parsedBodyFat;
    if (rawBodyFat.isNotEmpty) {
      parsedBodyFat = double.tryParse(rawBodyFat);
      if (parsedBodyFat == null || parsedBodyFat <= 0 || parsedBodyFat >= 100) {
        setState(() {
          _errorText = '体脂肪率は 0〜100 未満の数値で入力してください';
        });
        return;
      }
    }

    Navigator.of(context).pop(
      WeightRecord(
        weightKg: parsedWeight,
        bodyFatPercent: parsedBodyFat,
        recordedAt: widget.recordedAt,
        source: WeightSource.manual,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('体重を記録'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const Key('weight_input_field'),
              controller: _weightController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: '体重',
                hintText: '例: 65.4',
                suffixText: 'kg',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('body_fat_input_field'),
              controller: _bodyFatController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: '体脂肪率（任意）',
                hintText: '例: 18.5',
                suffixText: '%',
              ),
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 10),
              Text(
                _errorText!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        FilledButton(
          key: const Key('weight_save_button'),
          onPressed: _submit,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

/// 整数を3桁ごとのカンマ区切り文字列に整形する（例: 8120 -> "8,120"）。
String _formatIntegerWithCommas(int value) {
  final isNegative = value < 0;
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final remaining = digits.length - i;
    if (i > 0 && remaining % 3 == 0) {
      buffer.write(',');
    }
    buffer.write(digits[i]);
  }
  return isNegative ? '-${buffer.toString()}' : buffer.toString();
}

/// 睡眠時間を「7時間15分」のように日本語表記へ整形する。
String _formatSleepDuration(Duration duration) {
  final totalMinutes = duration.inMinutes;
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  if (hours > 0) {
    return '$hours時間$minutes分';
  }
  return '$minutes分';
}

/// 前回比の体重差を「前回比 +0.3 kg / -0.4 kg / ±0.0 kg」に整形する。
String _formatWeightDiff(double diffKg) {
  final rounded = (diffKg * 10).round() / 10;
  if (rounded == 0) {
    return '前回比 ±0.0 kg';
  }
  if (rounded > 0) {
    return '前回比 +${rounded.toStringAsFixed(1)} kg';
  }
  return '前回比 ${rounded.toStringAsFixed(1)} kg';
}

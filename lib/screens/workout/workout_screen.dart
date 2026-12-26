import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/meal.dart';
import '../../models/weight_record.dart';
import '../../models/workout.dart';
import '../../models/workout_menu_exercise.dart';
import '../../services/health_service.dart';
import '../../services/pet_growth.dart';
import '../../services/pet_storage.dart';
import '../../services/weight_storage.dart';
import '../../services/workout_calorie_estimator.dart';
import '../../services/workout_storage.dart';
import 'workout_sheets.dart';

class WorkoutScreen extends StatefulWidget {
  /// メニュー画面から直接遷移した場合に展開する種目リスト（旧ルート互換）。
  final List<WorkoutMenuExercise>? selectedExercises;

  /// テストから基準日を固定できるようにする任意パラメータ（通常時は現在日を使用）。
  final DateTime? initialDate;

  /// 自重推定負荷・消費カロリー推定に使う体重取得サービス（テスト用差し替え可）。
  final WeightStorage? weightStorage;
  final HealthService? healthService;

  const WorkoutScreen({
    super.key,
    this.selectedExercises,
    this.initialDate,
    this.weightStorage,
    this.healthService,
  });

  @override
  State<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends State<WorkoutScreen> {
  final WorkoutStorage _workoutStorage = WorkoutStorage();
  final PetStorage _petStorage = PetStorage();
  late final WeightStorage _weightStorage;
  late final HealthService _healthService;
  final List<Workout> _workouts = [];
  List<WeightRecord> _manualWeights = const [];
  WeightRecord? _latestHealthWeight;

  // 画面に表示・集計する対象日（時刻は切り捨てて年月日のみで管理する）
  late DateTime _selectedDate;

  DateTime get _today => dateOnly(widget.initialDate ?? DateTime.now());

  bool get _isToday => isSameDate(_selectedDate, _today);

  List<Workout> get _selectedDateWorkouts =>
      filterWorkoutsByDate(_workouts, _selectedDate);

  /// 推定負荷・消費カロリー計算に用いる最新体重（手入力/Health Connect優先、無ければ65kg仮定）。
  ResolvedBodyWeight get _resolvedBodyWeight => resolveBodyWeightForEstimation(
    manualRecords: _manualWeights,
    healthRecords: _latestHealthWeight != null
        ? [_latestHealthWeight!]
        : const [],
  );

  @override
  void initState() {
    super.initState();
    _weightStorage = widget.weightStorage ?? WeightStorage();
    _healthService = widget.healthService ?? HealthService();
    _selectedDate = _today;
    _initializeWorkouts();
  }

  Future<void> _initializeWorkouts() async {
    final savedWorkouts = await _workoutStorage.loadWorkouts();
    List<WeightRecord> savedWeights = const [];
    try {
      savedWeights = await _weightStorage.loadRecords();
    } catch (_) {
      savedWeights = const [];
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _workouts
        ..clear()
        ..addAll(savedWorkouts);
      _manualWeights = savedWeights;
    });

    // Health Connect の最新体重も非同期で補完取得する（未連携・非対応環境では無視）
    _loadHealthWeight();

    // 旧ルート経由でメニュー種目が渡されていた場合は対象日の記録として展開する
    final initialExercises = widget.selectedExercises;
    if (initialExercises != null && initialExercises.isNotEmpty) {
      await _expandExercisesToSelectedDate(initialExercises);
    }
  }

  Future<void> _loadHealthWeight() async {
    try {
      final weight = await _healthService.getLatestWeight(now: _today);
      if (!mounted || weight == null) {
        return;
      }
      setState(() {
        _latestHealthWeight = weight;
      });
    } catch (_) {
      // 未対応環境やテスト環境では手入力・65kg仮定のまま継続する
    }
  }

  void _moveDate(int days) {
    setState(() {
      // Duration(days:) ではなく年月日を直接加減して、月跨ぎや時刻ズレを防ぐ
      _selectedDate = DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day + days,
      );
    });
  }

  String _formatDate(DateTime date) {
    final formatted = '${date.year}年${date.month}月${date.day}日';
    return _isToday ? '$formatted（今日）' : formatted;
  }

  DateTime _buildRecordDateTime({int offsetSeconds = 0}) {
    final now = DateTime.now();
    return DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      now.hour,
      now.minute,
      now.second + offsetSeconds,
    );
  }

  /// 新規に実績（done）として記録された筋トレだけを育成状態に反映して保存する。
  /// 予定（planned）の登録では経験値・筋肉・連続記録を増やさない。
  Future<void> _applyWorkoutsToPet(List<Workout> addedWorkouts) async {
    final doneWorkouts = addedWorkouts.where((w) => w.isDone).toList();
    if (doneWorkouts.isEmpty) {
      return;
    }
    var pet = await _petStorage.loadPetState();
    // 前回記録から日数が空いていた場合は衰退を反映してから今回の実績を加算する
    pet = applyDecay(pet, doneWorkouts.first.date);
    for (final workout in doneWorkouts) {
      pet = applyWorkout(pet, workout);
    }
    await _petStorage.savePetState(pet);
  }

  /// ボトムシートを開いて種目追加・予定登録・保存済みメニュー選択を完結させる。
  Future<void> _openComposerSheet({
    required WorkoutComposerTab initialTab,
    WorkoutStatus initialStatus = WorkoutStatus.done,
  }) async {
    final result = await showModalBottomSheet<WorkoutComposerResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => WorkoutComposerSheet(
        workoutHistory: List<Workout>.unmodifiable(_workouts),
        targetDate: _selectedDate,
        initialTab: initialTab,
        initialStatus: initialStatus,
        bodyWeight: _resolvedBodyWeight,
      ),
    );

    if (!mounted || result == null || result.workouts.isEmpty) {
      return;
    }

    setState(() {
      _workouts.addAll(result.workouts);
      _selectedDate = dateOnly(result.workouts.first.date);
    });

    await _workoutStorage.saveWorkouts(_workouts);
    // 予定登録のみの場合は _applyWorkoutsToPet 内で何もしない
    await _applyWorkoutsToPet(result.workouts);

    if (!mounted) {
      return;
    }

    if (result.expandedMenuName != null) {
      final isPlanned = result.workouts.every((w) => w.isPlanned);
      final actionLabel = isPlanned ? '予定に追加' : '記録に展開';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '「${result.expandedMenuName}」の${result.workouts.length}種目を$actionLabelしました',
          ),
        ),
      );
    } else if (result.savedMenuName != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('メニュー「${result.savedMenuName}」も保存しました'),
        ),
      );
    }
  }

  Future<void> _addWorkout() {
    return _openComposerSheet(
      initialTab: WorkoutComposerTab.compose,
      initialStatus: WorkoutStatus.done,
    );
  }

  Future<void> _openMenuSheet() {
    return _openComposerSheet(
      initialTab: WorkoutComposerTab.savedMenus,
    );
  }

  Future<void> _editWorkout(Workout target) async {
    final index = _workouts.indexOf(target);
    if (index < 0) {
      return;
    }

    final result = await showModalBottomSheet<WorkoutEditResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => WorkoutEditSheet(
        initialWorkout: target,
        workoutHistory: List<Workout>.unmodifiable(_workouts),
        bodyWeight: _resolvedBodyWeight,
      ),
    );

    if (!mounted || result == null) {
      return;
    }

    setState(() {
      _workouts[index] = result.workout;
    });

    await _workoutStorage.saveWorkouts(_workouts);

    // 予定から実績へ初めて切り替わったときだけ育成連動を発火する。
    // 既存の実績編集や予定のままの更新では経験値を加算しない。
    if (result.completedFromPlan) {
      await _applyWorkoutsToPet([result.workout]);
    }
  }

  Future<void> _deleteWorkout(Workout target) async {
    final index = _workouts.indexOf(target);
    if (index < 0) {
      return;
    }

    setState(() {
      _workouts.removeAt(index);
    });

    await _workoutStorage.saveWorkouts(_workouts);
  }

  /// 保存済みメニューの種目群を対象日の記録として展開し、保存・育成反映を行う（旧ルート互換）。
  Future<void> _expandExercisesToSelectedDate(
    List<WorkoutMenuExercise> exercises, {
    String? menuName,
  }) async {
    final expanded = <Workout>[];
    for (var i = 0; i < exercises.length; i++) {
      final exercise = exercises[i];
      expanded.add(
        Workout(
          exerciseName: exercise.exerciseName,
          weight: exercise.weight,
          reps: exercise.reps,
          sets: exercise.sets,
          rir: exercise.rir,
          isBodyweight: exercise.isBodyweight,
          isCardio: exercise.isCardio,
          durationMinutes: exercise.durationMinutes,
          distanceKm: exercise.distanceKm,
          // メニュー内の並び順が同日の履歴順と一致するよう秒を1秒ずつずらす
          date: _buildRecordDateTime(offsetSeconds: i),
        ),
      );
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _workouts.addAll(expanded);
    });

    await _workoutStorage.saveWorkouts(_workouts);
    await _applyWorkoutsToPet(expanded);

    if (!mounted || menuName == null) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('「$menuName」の${expanded.length}種目を記録に展開しました'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appBarTitle = _isToday
        ? '今日のトレーニング'
        : '${_selectedDate.month}月${_selectedDate.day}日のトレーニング';
    final dayWorkouts = _selectedDateWorkouts;

    return Scaffold(
      appBar: AppBar(
        title: Text(appBarTitle),
        actions: [
          IconButton(
            key: const Key('workout_menu_appbar_button'),
            onPressed: _openMenuSheet,
            icon: const Icon(Icons.list_alt_rounded),
            tooltip: 'トレーニングメニュー',
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildDateSelector(),
                  const SizedBox(height: 12),
                  _buildSummaryCard(dayWorkouts),
                  const SizedBox(height: 16),
                  if (dayWorkouts.isEmpty)
                    _buildEmptyStateCard()
                  else
                    for (var i = 0; i < dayWorkouts.length; i++) ...[
                      _buildWorkoutCard(dayWorkouts[i]),
                      if (i < dayWorkouts.length - 1)
                        const SizedBox(height: 12),
                    ],
                ],
              ),
            ),
          ),
          _buildBottomActionBar(),
        ],
      ),
    );
  }

  /// 食事画面と揃えたコンパクトな1行の日付ナビゲーション（前日・日付・翌日）。
  Widget _buildDateSelector() {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Container(
      key: const Key('workout_date_selector'),
      decoration: BoxDecoration(
        color: AppColors.cardSurface,
        borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        children: [
          IconButton(
            onPressed: () => _moveDate(-1),
            icon: const Icon(Icons.chevron_left),
            tooltip: '前日',
            visualDensity: VisualDensity.compact,
          ),
          Expanded(
            child: Text(
              _formatDate(_selectedDate),
              textAlign: TextAlign.center,
              style: textTheme.titleSmall,
            ),
          ),
          IconButton(
            onPressed: () => _moveDate(1),
            icon: const Icon(Icons.chevron_right),
            tooltip: '翌日',
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  /// 対象日の実績ボリューム・種目数・セット数・推定消費カロリーと、予定がある場合の達成率・ギャップをまとめたサマリーカード。
  Widget _buildSummaryCard(List<Workout> dayWorkouts) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final bodyWeight = _resolvedBodyWeight;
    final progress = calculateDailyWorkoutProgress(
      dayWorkouts,
      bodyWeightKg: bodyWeight.weightKg,
    );
    final calorieSummary = estimateDailyWorkoutCalories(
      dayWorkouts,
      bodyWeight: bodyWeight,
    );
    final cardTitle = _isToday
        ? '今日のトレーニングサマリー'
        : '${_selectedDate.month}月${_selectedDate.day}日のサマリー';

    return Card(
      key: const Key('workout_summary_card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(cardTitle, style: textTheme.titleLarge),
            const SizedBox(height: 12),
            if (progress.isCardioOnly)
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: AppColors.expBar,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '有酸素時間  ',
                            style: textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          TextSpan(
                            text: '${progress.actualCardioMinutes}',
                            style: textTheme.headlineMedium?.copyWith(
                              color: AppColors.expBar,
                            ),
                          ),
                          TextSpan(
                            text: ' 分',
                            style: textTheme.titleMedium?.copyWith(
                              color: AppColors.expBar,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: AppColors.protein,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '総ボリューム  ',
                            style: textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          TextSpan(
                            text: formatWorkoutNumber(progress.actualVolume),
                            style: textTheme.headlineMedium?.copyWith(
                              color: AppColors.protein,
                            ),
                          ),
                          TextSpan(
                            text: ' kg',
                            style: textTheme.titleMedium?.copyWith(
                              color: AppColors.protein,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            if (progress.hasBodyweight) ...[
              const SizedBox(height: 4),
              Text(
                '※自重種目は推定負荷（${bodyWeight.noteLabel}×係数）で換算 / 実績合計 ${progress.actualTotalReps}回',
                key: const Key('workout_summary_bodyweight_note'),
                style: textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _SummaryPill(
                  icon: Icons.fitness_center_rounded,
                  label: '${progress.doneCount} 種目',
                ),
                if (!progress.isCardioOnly)
                  _SummaryPill(
                    icon: Icons.repeat_rounded,
                    label: '${progress.doneSets} セット',
                  ),
                if (progress.hasBodyweight && progress.actualTotalReps > 0)
                  _SummaryPill(
                    icon: Icons.accessibility_new_rounded,
                    label: '計 ${progress.actualTotalReps} 回',
                  ),
                if (progress.actualCardioMinutes > 0 && !progress.isCardioOnly)
                  _SummaryPill(
                    icon: Icons.directions_run_rounded,
                    label: '有酸素 ${progress.actualCardioMinutes} 分',
                  ),
                if (progress.actualCardioDistanceKm > 0)
                  _SummaryPill(
                    icon: Icons.route_rounded,
                    label:
                        '計 ${formatWorkoutNumber(progress.actualCardioDistanceKm)} km',
                  ),
                if (progress.remainingPlannedCount > 0)
                  _SummaryPill(
                    icon: Icons.event_note_rounded,
                    label: '予定 ${progress.remainingPlannedCount} 件',
                  ),
              ],
            ),
            if (calorieSummary.hasEstimate) ...[
              const SizedBox(height: 12),
              Container(
                key: const Key('workout_summary_estimated_calories'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.calories.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.local_fire_department_rounded,
                      size: 18,
                      color: AppColors.calories,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '推定消費 約 ${calorieSummary.roundedCalories} kcal',
                            style: textTheme.titleSmall?.copyWith(
                              color: AppColors.calories,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'METs目安・約${calorieSummary.totalDurationMinutes.toStringAsFixed(0)}分（${bodyWeight.noteLabel}）',
                            style: textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.calories.withValues(alpha: 0.16),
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
                ),
              ),
            ],
            if (progress.hasPlan) ...[
              const Divider(height: 24),
              _buildAchievementSection(progress),
            ],
          ],
        ),
      ),
    );
  }

  /// その日の予定ボリュームに対する達成率とギャップを表示するセクション。
  Widget _buildAchievementSection(DailyWorkoutProgress progress) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final rate = progress.achievementRate;
    final percent = progress.achievementPercent;
    final gap = progress.volumeGap;
    final completedPlanCount =
        progress.plannedCount - progress.remainingPlannedCount;

    final barValue = rate != null
        ? rate.clamp(0.0, 1.0)
        : (progress.plannedCount > 0
              ? (completedPlanCount / progress.plannedCount).clamp(0.0, 1.0)
              : 0.0);
    final accentColor = (rate != null && rate >= 1.0)
        ? AppColors.expBar
        : colorScheme.primary;

    return Column(
      key: const Key('workout_achievement_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('予定達成率', style: textTheme.titleSmall),
            const Spacer(),
            Text(
              percent != null
                  ? '$percent%'
                  : '$completedPlanCount / ${progress.plannedCount} 種目',
              key: const Key('workout_achievement_rate_text'),
              style: textTheme.titleMedium?.copyWith(color: accentColor),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: barValue,
          minHeight: 8,
          borderRadius: BorderRadius.circular(999),
          color: accentColor,
          backgroundColor: accentColor.withValues(alpha: 0.16),
        ),
        const SizedBox(height: 8),
        if (progress.isCardioOnly)
          Row(
            children: [
              Expanded(
                child: Text(
                  '予定 ${progress.plannedCardioMinutes} 分 / '
                  '実績 ${progress.actualCardioMinutes} 分',
                  style: textTheme.bodySmall,
                ),
              ),
              if (progress.cardioDurationGap != null)
                Text(
                  '差 ${formatSignedWorkoutInt(progress.cardioDurationGap!)} 分',
                  key: const Key('workout_daily_gap_text'),
                  style: textTheme.labelMedium?.copyWith(
                    color: progress.cardioDurationGap! >= 0
                        ? AppColors.expBar
                        : AppColors.fat,
                    fontWeight: FontWeight.bold,
                  ),
                ),
            ],
          )
        else ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  '予定 ${formatWorkoutNumber(progress.plannedVolume)} kg / '
                  '実績 ${formatWorkoutNumber(progress.actualVolume)} kg',
                  style: textTheme.bodySmall,
                ),
              ),
              if (gap != null)
                Text(
                  '差 ${formatSignedWorkoutNumber(gap)} kg',
                  key: const Key('workout_daily_gap_text'),
                  style: textTheme.labelMedium?.copyWith(
                    color: gap >= 0 ? AppColors.expBar : AppColors.fat,
                    fontWeight: FontWeight.bold,
                  ),
                ),
            ],
          ),
          if (progress.hasBodyweight && progress.plannedTotalReps > 0) ...[
            const SizedBox(height: 4),
            Text(
              '回数合計: 予定 ${progress.plannedTotalReps}回 / 実績 ${progress.actualTotalReps}回'
              '（差 ${formatSignedWorkoutInt(progress.repsGap ?? 0)}回）',
              key: const Key('workout_daily_reps_gap_text'),
              style: textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (progress.plannedCardioMinutes > 0) ...[
            const SizedBox(height: 4),
            Text(
              '有酸素: 予定 ${progress.plannedCardioMinutes}分 / 実績 ${progress.actualCardioMinutes}分'
              '（差 ${formatSignedWorkoutInt(progress.cardioDurationGap ?? 0)}分）',
              key: const Key('workout_daily_cardio_gap_text'),
              style: textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildEmptyStateCard() {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Card(
      key: const Key('workout_empty_card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: Column(
          children: [
            Icon(
              Icons.fitness_center_rounded,
              size: 36,
              color: colorScheme.primary.withValues(alpha: 0.7),
            ),
            const SizedBox(height: 10),
            Text(
              'まだトレーニングがありません',
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              '「＋種目を追加」または保存済みメニューから記録を始めましょう',
              textAlign: TextAlign.center,
              style: textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  /// 種目ごとの全幅カード。
  /// 予定カードは薄い表示＋「予定」バッジで区別し、タップで実績入力モーダルを開く。
  /// 実績カードは通常表示し、予定由来なら種目ごとのボリューム差を表示する。
  Widget _buildWorkoutCard(Workout workout) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final globalIndex = _workouts.indexOf(workout);
    final isPlanned = workout.isPlanned;
    final bodyWeight = _resolvedBodyWeight;
    final effectiveVol = workout.effectiveVolume(
      bodyWeightKg: bodyWeight.weightKg,
    );
    final plannedEffVol = workout.plannedEffectiveVolume(
      bodyWeightKg: bodyWeight.weightKg,
    );
    final gap = workout.effectiveVolumeGap(bodyWeightKg: bodyWeight.weightKg);
    final repsGap = workout.repsGap;
    final durationGap = workout.durationGap;
    final calorieEstimate = estimateWorkoutCalories(
      workout,
      bodyWeight: bodyWeight,
    );

    final previousWorkout = isPlanned
        ? null
        : findPreviousWorkoutFor(
            _workouts,
            workout,
            targetIndex: globalIndex >= 0 ? globalIndex : null,
          );

    final volumeLabel = workout.isCardio
        ? (isPlanned
              ? '予定消費 約 ${calorieEstimate.roundedCalories} kcal'
              : '推定消費 約 ${calorieEstimate.roundedCalories} kcal')
        : (workout.isBodyweight
              ? (isPlanned
                    ? '予定 ${workout.totalReps}回（推定負荷 ${formatWorkoutNumber(effectiveVol)} kg）'
                    : '合計 ${workout.totalReps}回（推定負荷 ${formatWorkoutNumber(effectiveVol)} kg）')
              : (isPlanned
                    ? '予定ボリューム ${formatWorkoutNumber(workout.volume)} kg'
                    : 'ボリューム ${formatWorkoutNumber(workout.volume)} kg'));

    final cardContent = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: isPlanned
                      ? colorScheme.surfaceContainerHighest
                      : (workout.isCardio
                            ? AppColors.expBar.withValues(alpha: 0.16)
                            : colorScheme.primaryContainer.withValues(
                                alpha: 0.6,
                              )),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(
                  isPlanned
                      ? Icons.event_note_rounded
                      : (workout.isCardio
                            ? _cardioIconFor(workout.exerciseName)
                            : (workout.isBodyweight
                                  ? Icons.accessibility_new_rounded
                                  : Icons.fitness_center_rounded)),
                  size: 19,
                  color: isPlanned
                      ? colorScheme.onSurfaceVariant
                      : (workout.isCardio
                            ? AppColors.expBar
                            : colorScheme.primary),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        workout.exerciseName,
                        style: textTheme.titleMedium?.copyWith(
                          color: isPlanned
                              ? colorScheme.onSurfaceVariant
                              : colorScheme.onSurface,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (workout.isCardio) ...[
                      const SizedBox(width: 6),
                      Container(
                        key: Key('workout_cardio_badge_$globalIndex'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.expBar.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '有酸素',
                          style: textTheme.labelSmall?.copyWith(
                            color: AppColors.expBar,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ] else if (workout.isBodyweight) ...[
                      const SizedBox(width: 6),
                      Container(
                        key: Key('workout_bodyweight_badge_$globalIndex'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.carbs.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '自重',
                          style: textTheme.labelSmall?.copyWith(
                            color: AppColors.carbs,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                    if (isPlanned) ...[
                      const SizedBox(width: 6),
                      Container(
                        key: Key('workout_planned_badge_$globalIndex'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer.withValues(
                            alpha: 0.8,
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '予定',
                          style: textTheme.labelSmall?.copyWith(
                            color: colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ] else if (workout.hasPlan) ...[
                      const SizedBox(width: 6),
                      Container(
                        key: Key('workout_done_badge_$globalIndex'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.expBar.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '実績',
                          style: textTheme.labelSmall?.copyWith(
                            color: AppColors.expBar,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                key: Key('delete_workout_$globalIndex'),
                onPressed: () => _deleteWorkout(workout),
                icon: Icon(
                  Icons.delete_outline,
                  size: 20,
                  color: colorScheme.onSurfaceVariant,
                ),
                tooltip: '削除',
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  formatWorkoutSpec(
                    weight: workout.weight,
                    reps: workout.reps,
                    sets: workout.sets,
                    isBodyweight: workout.isBodyweight,
                    isCardio: workout.isCardio,
                    durationMinutes: workout.durationMinutes,
                    distanceKm: workout.distanceKm,
                  ),
                  style: textTheme.titleMedium?.copyWith(
                    color: isPlanned
                        ? colorScheme.onSurfaceVariant
                        : colorScheme.onSurface,
                  ),
                ),
              ),
              if (!workout.isCardio)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'RIR ${workout.rir}',
                    style: textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  volumeLabel,
                  style: textTheme.titleSmall?.copyWith(
                    color: isPlanned
                        ? colorScheme.onSurfaceVariant
                        : (workout.isCardio
                              ? AppColors.calories
                              : AppColors.protein),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                isPlanned ? 'タップして実績入力' : 'タップして編集',
                style: textTheme.labelSmall?.copyWith(
                  color: isPlanned
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                  fontWeight: isPlanned ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            workout.isCardio
                ? 'METs ${calorieEstimate.mets.toStringAsFixed(1)}・${workout.effectiveDurationMinutes}分 / ${bodyWeight.noteLabel}'
                : '推定消費 約 ${calorieEstimate.roundedCalories} kcal'
                      '（METs ${calorieEstimate.mets.toStringAsFixed(1)}・'
                      '約${calorieEstimate.durationMinutes.toStringAsFixed(1)}分 / ${bodyWeight.noteLabel}）',
            key: Key('workout_card_calories_$globalIndex'),
            style: textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          if (workout.isCardio && isPlanned && durationGap != null) ...[
            const SizedBox(height: 6),
            Text(
              '予定との差 ${formatSignedWorkoutInt(durationGap)}分（未実施）',
              key: Key('workout_gap_$globalIndex'),
              style: textTheme.bodySmall,
            ),
          ] else if (workout.isCardio &&
              !isPlanned &&
              workout.hasPlan &&
              workout.plannedDuration != null &&
              durationGap != null) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '予定 ${formatCardioSpec(durationMinutes: workout.plannedDuration!, distanceKm: workout.plannedDistance)}',
                  style: textTheme.bodySmall,
                ),
                Container(
                  key: Key('workout_gap_$globalIndex'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: (durationGap >= 0 ? AppColors.expBar : AppColors.fat)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '差 ${formatSignedWorkoutInt(durationGap)}分',
                    style: textTheme.labelSmall?.copyWith(
                      color: durationGap >= 0
                          ? AppColors.expBar
                          : AppColors.fat,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ] else if (!workout.isCardio && isPlanned && gap != null) ...[
            const SizedBox(height: 6),
            Text(
              effectiveVol > 0
                  ? (workout.isBodyweight && repsGap != null
                        ? '予定との差 ${formatSignedWorkoutInt(repsGap)}回 / '
                              '${formatSignedWorkoutNumber(gap)} kg（未実施）'
                        : '予定との差 ${formatSignedWorkoutNumber(gap)} kg（未実施）')
                  : '未実施',
              key: Key('workout_gap_$globalIndex'),
              style: textTheme.bodySmall,
            ),
          ] else if (!workout.isCardio &&
              !isPlanned &&
              workout.hasPlan &&
              plannedEffVol != null &&
              gap != null) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  workout.isBodyweight && workout.plannedTotalReps != null
                      ? '予定 ${workout.plannedTotalReps}回（推定 ${formatWorkoutNumber(plannedEffVol)} kg）'
                      : '予定 ${formatWorkoutNumber(plannedEffVol)} kg',
                  style: textTheme.bodySmall,
                ),
                Container(
                  key: Key('workout_gap_$globalIndex'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: (gap >= 0 ? AppColors.expBar : AppColors.fat)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    workout.isBodyweight && repsGap != null
                        ? '差 ${formatSignedWorkoutInt(repsGap)}回（${formatSignedWorkoutNumber(gap)} kg）'
                        : '差 ${formatSignedWorkoutNumber(gap)} kg',
                    style: textTheme.labelSmall?.copyWith(
                      color: gap >= 0 ? AppColors.expBar : AppColors.fat,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (previousWorkout != null) ...[
            const Divider(height: 20),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '前回: ${formatWorkoutSpec(weight: previousWorkout.weight, reps: previousWorkout.reps, sets: previousWorkout.sets, isBodyweight: previousWorkout.isBodyweight, isCardio: previousWorkout.isCardio, durationMinutes: previousWorkout.durationMinutes, distanceKm: previousWorkout.distanceKm)}'
                    '${(!previousWorkout.isCardio && previousWorkout.isBodyweight) ? '（計${previousWorkout.totalReps}回）' : ''}',
                    style: textTheme.bodySmall,
                  ),
                ),
                _buildProgressBadge(previousWorkout, workout),
              ],
            ),
          ],
        ],
      ),
    );

    return Card(
      key: Key('workout_card_${workout.exerciseName}_$globalIndex'),
      margin: EdgeInsets.zero,
      elevation: isPlanned ? 0 : null,
      color: isPlanned
          ? colorScheme.surfaceContainerLow.withValues(alpha: 0.65)
          : AppColors.cardSurface,
      shape: isPlanned
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.cardRadius),
              side: BorderSide(
                color: colorScheme.outlineVariant.withValues(alpha: 0.8),
              ),
            )
          : null,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _editWorkout(workout),
        child: isPlanned
            ? Opacity(opacity: 0.78, child: cardContent)
            : cardContent,
      ),
    );
  }

  IconData _cardioIconFor(String exerciseName) {
    if (exerciseName.contains('散歩') || exerciseName.contains('ウォーキング')) {
      return Icons.directions_walk_rounded;
    }
    if (exerciseName.contains('サイクリング') ||
        exerciseName.contains('バイク') ||
        exerciseName.contains('自転車')) {
      return Icons.directions_bike_rounded;
    }
    if (exerciseName.contains('水泳') || exerciseName.contains('スイミング')) {
      return Icons.pool_rounded;
    }
    return Icons.directions_run_rounded;
  }

  Widget _buildProgressBadge(Workout previous, Workout current) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    final label = describeWorkoutProgress(
      previous,
      current,
      bodyWeightKg: _resolvedBodyWeight.weightKg,
    );

    if (label == null) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: textTheme.labelMedium?.copyWith(
          color: colorScheme.primary,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  /// 片手で押しやすい画面下部のアクションバー（「メニューから開始」「＋種目を追加」）。
  Widget _buildBottomActionBar() {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.background,
        border: Border(
          top: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                key: const Key('start_from_menu_button'),
                onPressed: _openMenuSheet,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                ),
                child: const Text('メニューから開始'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                key: const Key('add_workout_button'),
                onPressed: _addWorkout,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                ),
                child: const Text('＋種目を追加'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryPill extends StatelessWidget {
  final IconData icon;
  final String label;

  const _SummaryPill({
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: colorScheme.onSurfaceVariant),
          const SizedBox(width: 4),
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

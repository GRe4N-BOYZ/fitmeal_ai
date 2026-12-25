import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/meal.dart';
import '../../models/workout.dart';
import '../../models/workout_menu.dart';
import '../../models/workout_menu_exercise.dart';
import '../../services/pet_growth.dart';
import '../../services/pet_storage.dart';
import '../../services/workout_storage.dart';
import 'add_workout_screen.dart';
import 'workout_menu_screen.dart';

class WorkoutScreen extends StatefulWidget {
  /// メニュー画面から直接遷移した場合に展開する種目リスト（旧ルート互換）。
  final List<WorkoutMenuExercise>? selectedExercises;

  /// テストから基準日を固定できるようにする任意パラメータ（通常時は現在日を使用）。
  final DateTime? initialDate;

  const WorkoutScreen({
    super.key,
    this.selectedExercises,
    this.initialDate,
  });

  @override
  State<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends State<WorkoutScreen> {
  final WorkoutStorage _workoutStorage = WorkoutStorage();
  final PetStorage _petStorage = PetStorage();
  final List<Workout> _workouts = [];

  // 画面に表示・集計する対象日（時刻は切り捨てて年月日のみで管理する）
  late DateTime _selectedDate;

  DateTime get _today => dateOnly(widget.initialDate ?? DateTime.now());

  bool get _isToday => isSameDate(_selectedDate, _today);

  List<Workout> get _selectedDateWorkouts =>
      filterWorkoutsByDate(_workouts, _selectedDate);

  @override
  void initState() {
    super.initState();
    _selectedDate = _today;
    _initializeWorkouts();
  }

  Future<void> _initializeWorkouts() async {
    final savedWorkouts = await _workoutStorage.loadWorkouts();
    if (!mounted) {
      return;
    }

    setState(() {
      _workouts
        ..clear()
        ..addAll(savedWorkouts);
    });

    // 旧ルート経由でメニュー種目が渡されていた場合は対象日の記録として展開する
    final initialExercises = widget.selectedExercises;
    if (initialExercises != null && initialExercises.isNotEmpty) {
      await _expandExercisesToSelectedDate(initialExercises);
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

  /// 新規追加された筋トレ記録を育成状態に反映して保存する。
  Future<void> _applyWorkoutsToPet(List<Workout> addedWorkouts) async {
    if (addedWorkouts.isEmpty) {
      return;
    }
    var pet = await _petStorage.loadPetState();
    // 前回記録から日数が空いていた場合は衰退を反映してから今回の記録を加算する
    pet = applyDecay(pet, addedWorkouts.first.date);
    for (final workout in addedWorkouts) {
      pet = applyWorkout(pet, workout);
    }
    await _petStorage.savePetState(pet);
  }

  Future<void> _addWorkout() async {
    final Workout? workout = await Navigator.push<Workout>(
      context,
      MaterialPageRoute(
        builder: (context) => AddWorkoutScreen(
          workoutHistory: List<Workout>.unmodifiable(_workouts),
          targetDate: _selectedDate,
        ),
      ),
    );

    if (workout == null) {
      return;
    }

    setState(() {
      _workouts.add(workout);
      _selectedDate = dateOnly(workout.date);
    });

    await _workoutStorage.saveWorkouts(_workouts);
    await _applyWorkoutsToPet([workout]);
  }

  Future<void> _editWorkout(Workout target) async {
    final index = _workouts.indexOf(target);
    if (index < 0) {
      return;
    }

    final Workout? updated = await Navigator.push<Workout>(
      context,
      MaterialPageRoute(
        builder: (context) => AddWorkoutScreen(
          initialWorkout: target,
          workoutHistory: List<Workout>.unmodifiable(_workouts),
          targetDate: _selectedDate,
        ),
      ),
    );

    if (updated == null) {
      return;
    }

    setState(() {
      _workouts[index] = updated;
    });

    // 既存記録の編集では経験値の二重加算を防ぐため保存のみ行う
    await _workoutStorage.saveWorkouts(_workouts);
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

  Future<void> _openMenuScreen() async {
    final WorkoutMenu? selectedMenu = await Navigator.push<WorkoutMenu>(
      context,
      MaterialPageRoute(
        builder: (context) => const WorkoutMenuScreen(selectMode: true),
      ),
    );

    if (!mounted || selectedMenu == null || selectedMenu.exercises.isEmpty) {
      return;
    }

    await _expandExercisesToSelectedDate(
      selectedMenu.exercises,
      menuName: selectedMenu.name,
    );
  }

  /// 保存済みメニューの種目群を対象日の記録として展開し、保存・育成反映を行う。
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
            onPressed: _openMenuScreen,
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

  /// 対象日の総ボリューム・種目数・合計セット数をまとめたサマリーカード。
  Widget _buildSummaryCard(List<Workout> dayWorkouts) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final totalVolume = calculateTotalVolume(dayWorkouts);
    final totalSets = dayWorkouts.fold<int>(0, (sum, w) => sum + w.sets);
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
                Text.rich(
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
                        text: formatWorkoutNumber(totalVolume),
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
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _SummaryPill(
                  icon: Icons.fitness_center_rounded,
                  label: '${dayWorkouts.length} 種目',
                ),
                const SizedBox(width: 8),
                _SummaryPill(
                  icon: Icons.repeat_rounded,
                  label: '$totalSets セット',
                ),
              ],
            ),
          ],
        ),
      ),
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

  /// 種目ごとの全幅カード。タップで編集画面へ遷移する。
  Widget _buildWorkoutCard(Workout workout) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final globalIndex = _workouts.indexOf(workout);
    final previousWorkout = findPreviousWorkoutFor(
      _workouts,
      workout,
      targetIndex: globalIndex >= 0 ? globalIndex : null,
    );

    return Card(
      key: Key('workout_card_${workout.exerciseName}_$globalIndex'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _editWorkout(workout),
        child: Padding(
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
                      color: colorScheme.primaryContainer.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.fitness_center_rounded,
                      size: 19,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      workout.exerciseName,
                      style: textTheme.titleMedium,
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
                      '${formatWorkoutNumber(workout.weight)}kg × '
                      '${workout.reps}回 × ${workout.sets}セット',
                      style: textTheme.titleMedium?.copyWith(
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ),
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
                  Text(
                    'ボリューム ${formatWorkoutNumber(workout.volume)} kg',
                    style: textTheme.titleSmall?.copyWith(
                      color: AppColors.protein,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'タップして編集',
                    style: textTheme.labelSmall,
                  ),
                ],
              ),
              if (previousWorkout != null) ...[
                const Divider(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '前回: ${formatWorkoutNumber(previousWorkout.weight)}kg × '
                        '${previousWorkout.reps}回 × ${previousWorkout.sets}セット',
                        style: textTheme.bodySmall,
                      ),
                    ),
                    _buildProgressBadge(previousWorkout, workout),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProgressBadge(Workout previous, Workout current) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    String? label;
    if (current.weight > previous.weight) {
      label = '🔥 重量UP';
    } else if (current.reps > previous.reps) {
      label = '📈 回数UP';
    } else if (current.volume > previous.volume) {
      label = '📈 ボリュームUP';
    }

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
                onPressed: _openMenuScreen,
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

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/workout.dart';
import '../../models/workout_preset.dart';
import '../../services/workout_calorie_estimator.dart';
import '../../services/workout_storage.dart';

class AddWorkoutScreen extends StatefulWidget {
  /// 編集対象の記録。null の場合は新規追加モード。
  final Workout? initialWorkout;

  /// 前回記録の検索・最近やった種目の抽出に使う履歴一覧。
  /// 未指定時は WorkoutStorage から読み込む。
  final List<Workout>? workoutHistory;

  /// 新規記録時の保存先日付（WorkoutScreen で選択中の日付）。未指定時は現在日時。
  final DateTime? targetDate;

  /// 推定負荷・消費カロリー計算用の体重情報（未指定時は 65kg 仮定）。
  final ResolvedBodyWeight bodyWeight;

  const AddWorkoutScreen({
    super.key,
    this.initialWorkout,
    this.workoutHistory,
    this.targetDate,
    this.bodyWeight = const ResolvedBodyWeight.assumed(),
  });

  @override
  State<AddWorkoutScreen> createState() => _AddWorkoutScreenState();
}

class _AddWorkoutScreenState extends State<AddWorkoutScreen> {
  static const double _defaultWeight = 20.0;
  static const int _defaultReps = 10;
  static const int _defaultSets = 3;
  static const int _defaultRir = 2;

  final WorkoutStorage _workoutStorage = WorkoutStorage();

  final TextEditingController _exerciseController = TextEditingController();
  final TextEditingController _weightController = TextEditingController();
  final TextEditingController _repsController = TextEditingController();
  final TextEditingController _setsController = TextEditingController();
  final TextEditingController _rirController = TextEditingController();
  final TextEditingController _durationController = TextEditingController();
  final TextEditingController _distanceController = TextEditingController();

  List<Workout> _history = const [];
  List<Workout> _recentWorkouts = const [];
  List<String> _searchCandidates = const [];

  ExerciseBodyPart _selectedBodyPart = ExerciseBodyPart.chest;
  bool _isBodyweight = false;
  bool _isCardio = false;
  Workout? _previousWorkout;
  String? _errorMessage;

  bool get _isEditing => widget.initialWorkout != null;

  @override
  void initState() {
    super.initState();

    final initial = widget.initialWorkout;
    if (initial != null) {
      _exerciseController.text = initial.exerciseName;
      _weightController.text = formatWorkoutNumber(initial.weight);
      _repsController.text = (initial.reps > 0 ? initial.reps : _defaultReps)
          .toString();
      _setsController.text = (initial.sets > 0 ? initial.sets : _defaultSets)
          .toString();
      _rirController.text = initial.rir.toString();
      _durationController.text =
          (initial.durationMinutes ?? defaultCardioDurationMinutes).toString();
      _distanceController.text = initial.distanceKm != null
          ? formatWorkoutNumber(initial.distanceKm!)
          : '';
      _isCardio = initial.isCardio;
      _isBodyweight = initial.isCardio ? false : initial.isBodyweight;

      final preset = findExercisePresetByName(initial.exerciseName);
      if (preset != null) {
        _selectedBodyPart = preset.bodyPart;
      }
    } else {
      // 片手でもすぐステッパーで増減できるよう、標準的な初期値を入れておく
      _weightController.text = formatWorkoutNumber(_defaultWeight);
      _repsController.text = _defaultReps.toString();
      _setsController.text = _defaultSets.toString();
      _rirController.text = _defaultRir.toString();
      _durationController.text = defaultCardioDurationMinutes.toString();
    }

    if (widget.workoutHistory != null) {
      _applyHistory(widget.workoutHistory!);
    } else {
      _loadHistory();
    }
  }

  Future<void> _loadHistory() async {
    try {
      final loaded = await _workoutStorage.loadWorkouts();
      if (!mounted) {
        return;
      }
      setState(() {
        _applyHistory(loaded);
      });
    } catch (_) {
      // テスト環境などで SharedPreferences が未初期化の場合は履歴なしとして扱う
    }
  }

  void _applyHistory(List<Workout> history) {
    _history = history;
    _recentWorkouts = extractRecentUniqueWorkouts(history);

    final currentName = _exerciseController.text.trim();
    if (currentName.isNotEmpty) {
      _previousWorkout = findLatestWorkoutByExercise(
        _history,
        currentName,
        exclude: widget.initialWorkout,
      );
    }
  }

  @override
  void dispose() {
    _exerciseController.dispose();
    _weightController.dispose();
    _repsController.dispose();
    _setsController.dispose();
    _rirController.dispose();
    _durationController.dispose();
    _distanceController.dispose();
    super.dispose();
  }

  void _onExerciseQueryChanged(String value) {
    final trimmed = value.trim();
    setState(() {
      _errorMessage = null;
      _previousWorkout = findLatestWorkoutByExercise(
        _history,
        trimmed,
        exclude: widget.initialWorkout,
      );
      _searchCandidates = _buildSearchCandidates(trimmed);
    });
  }

  /// プリセットと過去の自由入力種目の両方から検索候補を組み立てる。
  List<String> _buildSearchCandidates(String query) {
    final results = searchExerciseNames(
      query: query,
      recentNames: _recentWorkouts.map((w) => w.exerciseName).toList(),
      limit: 6,
    );

    // すでに1件の候補と完全一致している場合は候補リストを閉じて見通しを保つ
    if (results.length == 1 && results.first == query) {
      return const [];
    }

    return results;
  }

  /// 候補・プリセットチップ・最近やった種目から種目を選択する。
  /// 前回記録があれば重量・回数・セット・RIR を自動入力する。
  void _selectExercise(String exerciseName) {
    final trimmed = exerciseName.trim();
    final previous = findLatestWorkoutByExercise(
      _history,
      trimmed,
      exclude: widget.initialWorkout,
    );
    final preset = findExercisePresetByName(trimmed);

    setState(() {
      _errorMessage = null;
      _exerciseController.text = trimmed;
      _searchCandidates = const [];
      _previousWorkout = previous;

      if (preset != null) {
        _selectedBodyPart = preset.bodyPart;
      }

      _isCardio =
          previous?.isCardio ??
          preset?.isCardio ??
          inferIsCardioExercise(trimmed);
      _isBodyweight = _isCardio
          ? false
          : (previous?.isBodyweight ??
                preset?.isBodyweight ??
                inferIsBodyweightExercise(trimmed));

      if (previous != null) {
        _applyWorkoutValues(previous);
      } else if (!_isEditing) {
        if (_isCardio) {
          _durationController.text = defaultCardioDurationMinutes.toString();
          _distanceController.clear();
        } else {
          // 前回記録が無い新規入力時は、自重種目なら 0kg、それ以外は 20kg を目安にする
          final defaultWeight = _isBodyweight ? 0.0 : _defaultWeight;
          _weightController.text = formatWorkoutNumber(defaultWeight);
          _repsController.text = _defaultReps.toString();
          _setsController.text = _defaultSets.toString();
          _rirController.text = _defaultRir.toString();
        }
      }
    });
  }

  void _applyWorkoutValues(Workout source) {
    _isCardio = source.isCardio;
    _isBodyweight = source.isCardio ? false : source.isBodyweight;
    if (source.isCardio) {
      _durationController.text =
          (source.durationMinutes ?? defaultCardioDurationMinutes).toString();
      _distanceController.text = source.distanceKm != null
          ? formatWorkoutNumber(source.distanceKm!)
          : '';
    } else {
      _weightController.text = formatWorkoutNumber(source.weight);
      _repsController.text = source.reps.toString();
      _setsController.text = source.sets.toString();
      _rirController.text = source.rir.toString();
    }
  }

  void _clearExercise() {
    setState(() {
      _exerciseController.clear();
      _searchCandidates = const [];
      _previousWorkout = null;
      _errorMessage = null;
    });
  }

  /// 重量を 2.5kg 刻みで増減する（0kg 未満にはしない）。
  void _stepWeight(double delta) {
    final current = double.tryParse(_weightController.text.trim()) ?? 0.0;
    final rawNext = current + delta;
    // 2.5kg 刻み操作での浮動小数点誤差を防ぐため小数第1位で丸める
    final clamped = rawNext < 0.0 ? 0.0 : (rawNext * 10).round() / 10.0;
    setState(() {
      _errorMessage = null;
      _weightController.text = formatWorkoutNumber(clamped);
    });
  }

  /// 有酸素距離を 0.5km 刻みで増減する（0以下は空欄に戻す）。
  void _stepDistance(double delta) {
    final current = double.tryParse(_distanceController.text.trim()) ?? 0.0;
    final rawNext = current + delta;
    final rounded = rawNext <= 0.0 ? 0.0 : (rawNext * 10).round() / 10.0;
    setState(() {
      _errorMessage = null;
      _distanceController.text = rounded > 0 ? formatWorkoutNumber(rounded) : '';
    });
  }

  /// 整数項目（回数・セット数・RIR・時間）を刻み値で増減する。
  void _stepInt(TextEditingController controller, int delta, {required int min}) {
    final current = int.tryParse(controller.text.trim()) ?? min;
    final next = current + delta;
    final clamped = next < min ? min : next;
    setState(() {
      _errorMessage = null;
      controller.text = clamped.toString();
    });
  }

  double? _calculateCurrentVolume() {
    if (_isCardio) {
      return null;
    }
    final rawWeight = _weightController.text.trim();
    final weight = (_isBodyweight && rawWeight.isEmpty)
        ? 0.0
        : double.tryParse(rawWeight);
    final reps = int.tryParse(_repsController.text.trim());
    final sets = int.tryParse(_setsController.text.trim());
    if (weight == null || weight < 0 || reps == null || reps <= 0 || sets == null || sets <= 0) {
      return null;
    }
    if (_isBodyweight) {
      final factor = resolveBodyweightFactor(_exerciseController.text.trim());
      return (widget.bodyWeight.weightKg * factor + weight) * reps * sets;
    }
    return weight * reps * sets;
  }

  DateTime _resolveRecordDate() {
    final initial = widget.initialWorkout;
    if (initial != null) {
      return initial.date;
    }

    final target = widget.targetDate;
    final now = DateTime.now();
    if (target == null) {
      return now;
    }

    // 選択中の日付に現在時刻を組み合わせて、同日内の追加順が保たれるようにする
    return DateTime(
      target.year,
      target.month,
      target.day,
      now.hour,
      now.minute,
      now.second,
    );
  }

  void _saveWorkout() {
    final exerciseName = _exerciseController.text.trim();
    if (exerciseName.isEmpty) {
      setState(() {
        _errorMessage = '種目名を入力または選択してください';
      });
      return;
    }

    if (_isCardio) {
      final duration = int.tryParse(_durationController.text.trim());
      final rawDistance = _distanceController.text.trim();
      final parsedDistance = rawDistance.isEmpty
          ? null
          : double.tryParse(rawDistance);

      if (duration == null || duration <= 0) {
        setState(() {
          _errorMessage = '時間は 1 以上の整数（分）で入力してください';
        });
        return;
      }
      if (rawDistance.isNotEmpty &&
          (parsedDistance == null || parsedDistance < 0)) {
        setState(() {
          _errorMessage = '距離は 0 以上の数値で入力してください';
        });
        return;
      }

      final workout = Workout(
        exerciseName: exerciseName,
        isCardio: true,
        durationMinutes: duration,
        distanceKm: (parsedDistance != null && parsedDistance > 0)
            ? parsedDistance
            : null,
        date: _resolveRecordDate(),
      );
      Navigator.pop(context, workout);
      return;
    }

    final rawWeight = _weightController.text.trim();
    final weight = (_isBodyweight && rawWeight.isEmpty)
        ? 0.0
        : double.tryParse(rawWeight);
    final reps = int.tryParse(_repsController.text.trim());
    final sets = int.tryParse(_setsController.text.trim());
    final rir = int.tryParse(_rirController.text.trim());

    if (weight == null || weight < 0) {
      setState(() {
        _errorMessage = '重量は 0 以上の数値で入力してください';
      });
      return;
    }

    if (reps == null || reps <= 0) {
      setState(() {
        _errorMessage = '回数は 1 以上の整数で入力してください';
      });
      return;
    }

    if (sets == null || sets <= 0) {
      setState(() {
        _errorMessage = 'セット数は 1 以上の整数で入力してください';
      });
      return;
    }

    if (rir == null || rir < 0) {
      setState(() {
        _errorMessage = 'RIR は 0 以上の整数で入力してください';
      });
      return;
    }

    final workout = Workout(
      exerciseName: exerciseName,
      weight: weight,
      reps: reps,
      sets: sets,
      rir: rir,
      isBodyweight: _isBodyweight,
      date: _resolveRecordDate(),
    );

    Navigator.pop(context, workout);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final currentVolume = _calculateCurrentVolume();
    final parsedDuration = int.tryParse(_durationController.text.trim());
    final parsedDistance = double.tryParse(_distanceController.text.trim());
    final currentDuration =
        (_isCardio && parsedDuration != null && parsedDuration > 0)
        ? parsedDuration
        : null;
    final parsedReps = int.tryParse(_repsController.text.trim());
    final parsedSets = int.tryParse(_setsController.text.trim());
    final currentTotalReps =
        (!_isCardio &&
            parsedReps != null &&
            parsedReps > 0 &&
            parsedSets != null &&
            parsedSets > 0)
        ? parsedReps * parsedSets
        : null;
    final calorieEstimate = _isCardio
        ? (currentDuration != null
              ? estimateCardioCalories(
                  exerciseName: _exerciseController.text.trim(),
                  durationMinutes: currentDuration,
                  bodyWeight: widget.bodyWeight,
                )
              : null)
        : ((parsedReps != null &&
                  parsedReps > 0 &&
                  parsedSets != null &&
                  parsedSets > 0)
              ? estimateExerciseCalories(
                  exerciseName: _exerciseController.text.trim(),
                  reps: parsedReps,
                  sets: parsedSets,
                  bodyWeight: widget.bodyWeight,
                )
              : null);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? '筋トレを編集' : '筋トレを追加'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 種目検索・自由入力欄
            TextField(
              key: const Key('exercise_search_field'),
              controller: _exerciseController,
              onChanged: _onExerciseQueryChanged,
              decoration: InputDecoration(
                hintText: '種目を検索または自由入力（例：ベンチプレス）',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _exerciseController.text.isNotEmpty
                    ? IconButton(
                        tooltip: 'クリア',
                        onPressed: _clearExercise,
                        icon: const Icon(Icons.close),
                      )
                    : null,
              ),
            ),

            // 検索候補ドロップダウン
            if (_searchCandidates.isNotEmpty)
              Card(
                key: const Key('exercise_search_candidates'),
                margin: const EdgeInsets.only(top: 8),
                child: Column(
                  children: _searchCandidates.map((name) {
                    final prev = findLatestWorkoutByExercise(
                      _history,
                      name,
                      exclude: widget.initialWorkout,
                    );
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        prev != null ? Icons.history : Icons.fitness_center,
                        size: 18,
                        color: colorScheme.primary,
                      ),
                      title: Text(name),
                      subtitle: prev != null
                          ? Text(
                              '前回: ${formatWorkoutSpec(weight: prev.weight, reps: prev.reps, sets: prev.sets, isBodyweight: prev.isBodyweight, isCardio: prev.isCardio, durationMinutes: prev.durationMinutes, distanceKm: prev.distanceKm)}',
                            )
                          : null,
                      onTap: () => _selectExercise(name),
                    );
                  }).toList(),
                ),
              ),

            // 最近やった種目
            _buildRecentWorkoutsSection(),

            // 部位別プリセットチップ
            _buildBodyPartPresetsSection(),

            // 前回記録バナー（選択種目に過去記録がある場合）
            if (_previousWorkout != null)
              _buildPreviousWorkoutBanner(_previousWorkout!),

            const SizedBox(height: 16),

            // 重量・回数・セット数・RIR または 有酸素（時間・距離）のステッパー＋直接入力カード
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_isCardio) ...[
                      SwitchListTile(
                        key: const Key('cardio_toggle'),
                        value: _isCardio,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          '有酸素運動（時間・距離で記録）',
                          style: textTheme.bodyMedium,
                        ),
                        onChanged: (value) {
                          setState(() {
                            _isCardio = value;
                            _errorMessage = null;
                          });
                        },
                      ),
                      const Divider(height: 16),
                      _NumberStepperRow(
                        label: '時間',
                        helperText: '5分刻み（直接入力可）',
                        suffixText: '分',
                        controller: _durationController,
                        allowDecimal: false,
                        fieldKey: const Key('duration_field'),
                        decrementKey: const Key('duration_decrement'),
                        incrementKey: const Key('duration_increment'),
                        onDecrement: () =>
                            _stepInt(_durationController, -5, min: 1),
                        onIncrement: () =>
                            _stepInt(_durationController, 5, min: 1),
                        onChanged: (_) => setState(() => _errorMessage = null),
                      ),
                      const Divider(height: 24),
                      _NumberStepperRow(
                        label: '距離（任意）',
                        helperText: '空欄でもOK（0.5km刻み）',
                        suffixText: 'km',
                        controller: _distanceController,
                        allowDecimal: true,
                        fieldKey: const Key('distance_field'),
                        decrementKey: const Key('distance_decrement'),
                        incrementKey: const Key('distance_increment'),
                        onDecrement: () => _stepDistance(-0.5),
                        onIncrement: () => _stepDistance(0.5),
                        onChanged: (_) => setState(() => _errorMessage = null),
                      ),
                    ] else ...[
                      SwitchListTile(
                        key: const Key('bodyweight_toggle'),
                        value: _isBodyweight,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          '自重種目（重量入力を任意にする）',
                          style: textTheme.bodyMedium,
                        ),
                        onChanged: (value) {
                          setState(() {
                            _isBodyweight = value;
                            _errorMessage = null;
                            if (value) {
                              final currentW = double.tryParse(
                                _weightController.text.trim(),
                              );
                              if (currentW == _defaultWeight) {
                                _weightController.text = '0';
                              }
                            } else if (_weightController.text.trim().isEmpty) {
                              _weightController.text = formatWorkoutNumber(
                                _defaultWeight,
                              );
                            }
                          });
                        },
                      ),
                      SwitchListTile(
                        key: const Key('cardio_toggle'),
                        value: _isCardio,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          '有酸素運動（時間・距離で記録）',
                          style: textTheme.bodyMedium,
                        ),
                        onChanged: (value) {
                          setState(() {
                            _isCardio = value;
                            if (value) {
                              _isBodyweight = false;
                              if (_durationController.text.trim().isEmpty) {
                                _durationController.text =
                                    defaultCardioDurationMinutes.toString();
                              }
                            }
                            _errorMessage = null;
                          });
                        },
                      ),
                      const Divider(height: 16),
                      _NumberStepperRow(
                        label: _isBodyweight ? '追加重量（任意）' : '重量',
                        helperText: _isBodyweight
                            ? '空欄または0kgで自重のみ'
                            : '2.5kg刻み（自重は0kg）',
                        suffixText: 'kg',
                        controller: _weightController,
                        allowDecimal: true,
                        fieldKey: const Key('weight_field'),
                        decrementKey: const Key('weight_decrement'),
                        incrementKey: const Key('weight_increment'),
                        onDecrement: () => _stepWeight(-2.5),
                        onIncrement: () => _stepWeight(2.5),
                        onChanged: (_) => setState(() => _errorMessage = null),
                      ),
                      const Divider(height: 24),
                      _NumberStepperRow(
                        label: '回数',
                        helperText: '1回刻み',
                        suffixText: '回',
                        controller: _repsController,
                        allowDecimal: false,
                        fieldKey: const Key('reps_field'),
                        decrementKey: const Key('reps_decrement'),
                        incrementKey: const Key('reps_increment'),
                        onDecrement: () => _stepInt(_repsController, -1, min: 1),
                        onIncrement: () => _stepInt(_repsController, 1, min: 1),
                        onChanged: (_) => setState(() => _errorMessage = null),
                      ),
                      const Divider(height: 24),
                      _NumberStepperRow(
                        label: 'セット数',
                        helperText: '1セット刻み',
                        suffixText: 'セット',
                        controller: _setsController,
                        allowDecimal: false,
                        fieldKey: const Key('sets_field'),
                        decrementKey: const Key('sets_decrement'),
                        incrementKey: const Key('sets_increment'),
                        onDecrement: () => _stepInt(_setsController, -1, min: 1),
                        onIncrement: () => _stepInt(_setsController, 1, min: 1),
                        onChanged: (_) => setState(() => _errorMessage = null),
                      ),
                      const Divider(height: 24),
                      _NumberStepperRow(
                        label: '余裕（RIR）',
                        helperText: 'あと何回できたか（0=限界）',
                        suffixText: '回余裕',
                        controller: _rirController,
                        allowDecimal: false,
                        fieldKey: const Key('rir_field'),
                        decrementKey: const Key('rir_decrement'),
                        incrementKey: const Key('rir_increment'),
                        onDecrement: () => _stepInt(_rirController, -1, min: 0),
                        onIncrement: () => _stepInt(_rirController, 1, min: 0),
                        onChanged: (_) => setState(() => _errorMessage = null),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            // 有酸素プレビュー または ボリューム・推定消費カロリーのリアルタイム表示
            if (_isCardio && currentDuration != null) ...[
              const SizedBox(height: 12),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.directions_run_rounded,
                            size: 18,
                            color: AppColors.expBar,
                          ),
                          const SizedBox(width: 8),
                          Text('今回の有酸素', style: textTheme.titleSmall),
                          const Spacer(),
                          Text(
                            formatCardioSpec(
                              durationMinutes: currentDuration,
                              distanceKm:
                                  (parsedDistance != null && parsedDistance > 0)
                                  ? parsedDistance
                                  : null,
                            ),
                            key: const Key('volume_preview_text'),
                            style: textTheme.titleMedium?.copyWith(
                              color: AppColors.expBar,
                            ),
                          ),
                        ],
                      ),
                      if (calorieEstimate != null) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(
                              Icons.local_fire_department_rounded,
                              size: 16,
                              color: AppColors.calories,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '推定消費（METs ${calorieEstimate.mets.toStringAsFixed(1)}・${widget.bodyWeight.noteLabel}）',
                              style: textTheme.bodySmall,
                            ),
                            const Spacer(),
                            Text(
                              '約 ${calorieEstimate.roundedCalories} kcal',
                              key: const Key('calories_preview_text'),
                              style: textTheme.titleSmall?.copyWith(
                                color: AppColors.calories,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ] else if (currentVolume != null) ...[
              const SizedBox(height: 12),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.fitness_center_rounded,
                            size: 18,
                            color: AppColors.protein,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _isBodyweight ? '合計回数 / 推定負荷' : '今回のボリューム',
                            style: textTheme.titleSmall,
                          ),
                          const Spacer(),
                          Text(
                            _isBodyweight && currentTotalReps != null
                                ? '$currentTotalReps回（${formatWorkoutNumber(currentVolume)} kg）'
                                : '${formatWorkoutNumber(currentVolume)} kg',
                            key: const Key('volume_preview_text'),
                            style: textTheme.titleMedium?.copyWith(
                              color: AppColors.protein,
                            ),
                          ),
                        ],
                      ),
                      if (calorieEstimate != null) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(
                              Icons.local_fire_department_rounded,
                              size: 16,
                              color: AppColors.calories,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '推定消費（${widget.bodyWeight.noteLabel}）',
                              style: textTheme.bodySmall,
                            ),
                            const Spacer(),
                            Text(
                              '約 ${calorieEstimate.roundedCalories} kcal',
                              key: const Key('calories_preview_text'),
                              style: textTheme.titleSmall?.copyWith(
                                color: AppColors.calories,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],

            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                key: const Key('workout_error_message'),
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.error,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],

            const SizedBox(height: 20),

            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const Key('save_workout_button'),
                onPressed: _saveWorkout,
                icon: const Icon(Icons.check),
                label: Text(_isEditing ? '更新' : '保存'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentWorkoutsSection() {
    if (_recentWorkouts.isEmpty) {
      return const SizedBox.shrink();
    }

    final textTheme = Theme.of(context).textTheme;

    return Padding(
      key: const Key('recent_workouts_section'),
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('最近やった種目', style: textTheme.bodySmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _recentWorkouts
                .map(
                  (workout) => ActionChip(
                    avatar: const Icon(Icons.history, size: 16),
                    label: Text(workout.exerciseName),
                    onPressed: () => _selectExercise(workout.exerciseName),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildBodyPartPresetsSection() {
    final textTheme = Theme.of(context).textTheme;
    final selectedName = _exerciseController.text.trim();
    final presets = presetsForBodyPart(_selectedBodyPart);

    return Padding(
      key: const Key('body_part_presets_section'),
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('部位別プリセット', style: textTheme.bodySmall),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: ExerciseBodyPart.values.map((part) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: Key('body_part_chip_${part.name}'),
                    label: Text(part.label),
                    selected: _selectedBodyPart == part,
                    onSelected: (_) {
                      setState(() {
                        _selectedBodyPart = part;
                      });
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: presets.map((preset) {
              return ChoiceChip(
                label: Text(preset.name),
                selected: selectedName == preset.name,
                onSelected: (_) => _selectExercise(preset.name),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviousWorkoutBanner(Workout previous) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Padding(
      key: const Key('previous_workout_banner'),
      padding: const EdgeInsets.only(top: 14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: colorScheme.primaryContainer.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
          border: Border.all(
            color: colorScheme.primary.withValues(alpha: 0.25),
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.history_rounded,
              size: 18,
              color: colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '前回: ${formatWorkoutSpec(weight: previous.weight, reps: previous.reps, sets: previous.sets, isBodyweight: previous.isBodyweight, isCardio: previous.isCardio, durationMinutes: previous.durationMinutes, distanceKm: previous.distanceKm)}',
                    style: textTheme.titleSmall?.copyWith(
                      color: colorScheme.primary,
                    ),
                  ),
                  if (!previous.isCardio)
                    Text(
                      'RIR ${previous.rir}',
                      style: textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            TextButton(
              onPressed: () {
                setState(() {
                  _applyWorkoutValues(previous);
                });
              },
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('前回値'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 片手で増減しやすいステッパー（− / 数値入力欄 / ＋）の1項目分ウィジェット。
class _NumberStepperRow extends StatelessWidget {
  final String label;
  final String helperText;
  final String suffixText;
  final TextEditingController controller;
  final bool allowDecimal;
  final Key fieldKey;
  final Key decrementKey;
  final Key incrementKey;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final ValueChanged<String> onChanged;

  const _NumberStepperRow({
    required this.label,
    required this.helperText,
    required this.suffixText,
    required this.controller,
    required this.allowDecimal,
    required this.fieldKey,
    required this.decrementKey,
    required this.incrementKey,
    required this.onDecrement,
    required this.onIncrement,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label, style: textTheme.titleSmall),
            const Spacer(),
            Text(helperText, style: textTheme.bodySmall),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            IconButton.filledTonal(
              key: decrementKey,
              onPressed: onDecrement,
              tooltip: '$labelを減らす',
              icon: const Icon(Icons.remove),
              style: IconButton.styleFrom(
                minimumSize: const Size(48, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                key: fieldKey,
                controller: controller,
                onChanged: onChanged,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.numberWithOptions(
                  decimal: allowDecimal,
                ),
                style: textTheme.titleMedium,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  suffixText: suffixText,
                  suffixStyle: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            IconButton.filledTonal(
              key: incrementKey,
              onPressed: onIncrement,
              tooltip: '$labelを増やす',
              icon: const Icon(Icons.add),
              style: IconButton.styleFrom(
                minimumSize: const Size(48, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

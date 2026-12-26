import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/workout.dart';
import '../../models/workout_menu.dart';
import '../../models/workout_menu_exercise.dart';
import '../../models/workout_preset.dart';
import '../../services/workout_calorie_estimator.dart';
import '../../services/workout_menu_storage.dart';

/// モーダル（ボトムシート）で最初に開くタブ。
enum WorkoutComposerTab {
  compose,
  savedMenus,
}

/// 種目追加・メニュー選択ボトムシートから返却される結果。
class WorkoutComposerResult {
  /// 対象日へ追加するトレーニング一覧（予定または実績）。
  final List<Workout> workouts;

  /// 選択した組み合わせを新しい保存済みメニューとしても登録した場合のメニュー名。
  final String? savedMenuName;

  /// 保存済みメニューから展開した場合のメニュー名。
  final String? expandedMenuName;

  const WorkoutComposerResult({
    required this.workouts,
    this.savedMenuName,
    this.expandedMenuName,
  });
}

/// 種目編集・実績入力ボトムシートから返却される結果。
class WorkoutEditResult {
  final Workout workout;

  /// 予定から実績へ初めて切り替わったかどうか。
  /// true のときだけ育成連動（applyWorkout）を発火させる。
  final bool completedFromPlan;

  const WorkoutEditResult({
    required this.workout,
    required this.completedFromPlan,
  });
}

/// 筋トレ画面から種目の組み合わせ・予定/実績登録・保存済みメニュー選択を
/// 画面遷移なしで完結させるボトムシート。
class WorkoutComposerSheet extends StatefulWidget {
  final List<Workout> workoutHistory;
  final DateTime targetDate;
  final WorkoutComposerTab initialTab;
  final WorkoutStatus initialStatus;
  final ResolvedBodyWeight bodyWeight;

  const WorkoutComposerSheet({
    super.key,
    required this.workoutHistory,
    required this.targetDate,
    this.initialTab = WorkoutComposerTab.compose,
    this.initialStatus = WorkoutStatus.done,
    this.bodyWeight = const ResolvedBodyWeight.assumed(),
  });

  @override
  State<WorkoutComposerSheet> createState() => _WorkoutComposerSheetState();
}

class _WorkoutComposerSheetState extends State<WorkoutComposerSheet> {
  static const double _defaultWeight = 20.0;
  static const int _defaultReps = 10;
  static const int _defaultSets = 3;
  static const int _defaultRir = 2;

  final WorkoutMenuStorage _menuStorage = WorkoutMenuStorage();
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _menuNameController = TextEditingController();

  late WorkoutComposerTab _activeTab;
  late WorkoutStatus _status;

  ExerciseBodyPart _selectedBodyPart = ExerciseBodyPart.chest;
  List<Workout> _recentWorkouts = const [];
  List<String> _searchCandidates = const [];
  List<WorkoutMenu> _savedMenus = const [];

  final List<_DraftExercise> _selectedItems = [];
  int _expandedIndex = -1;
  bool _saveAsMenu = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab;
    _status = widget.initialStatus;
    _recentWorkouts = extractRecentUniqueWorkouts(widget.workoutHistory);
    _loadSavedMenus();
  }

  Future<void> _loadSavedMenus() async {
    try {
      final loaded = await _menuStorage.loadMenus();
      if (!mounted) {
        return;
      }
      setState(() {
        _savedMenus = loaded;
      });
    } catch (_) {
      // テスト等で SharedPreferences が未初期化の場合は空一覧のままにする
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _menuNameController.dispose();
    for (final item in _selectedItems) {
      item.dispose();
    }
    super.dispose();
  }

  DateTime _buildRecordDateTime({int offsetSeconds = 0}) {
    final now = DateTime.now();
    return DateTime(
      widget.targetDate.year,
      widget.targetDate.month,
      widget.targetDate.day,
      now.hour,
      now.minute,
      now.second + offsetSeconds,
    );
  }

  void _onSearchChanged(String value) {
    final trimmed = value.trim();
    setState(() {
      _errorMessage = null;
      _searchCandidates = _buildSearchCandidates(trimmed);
    });
  }

  /// 過去の自由入力種目と定番プリセットの両方から検索候補を作る。
  List<String> _buildSearchCandidates(String query) {
    return searchExerciseNames(
      query: query,
      recentNames: _recentWorkouts.map((w) => w.exerciseName).toList(),
      limit: 6,
    );
  }

  /// 種目を選択中リストに追加する。前回実績があれば自動入力する。
  void _addExerciseToDraft(String exerciseName) {
    final trimmed = exerciseName.trim();
    if (trimmed.isEmpty) {
      return;
    }

    // すでに選択中であれば展開して調整しやすい状態にする
    final existingIndex = _selectedItems.indexWhere(
      (item) => item.exerciseName == trimmed,
    );
    if (existingIndex >= 0) {
      setState(() {
        _expandedIndex = existingIndex;
        _searchController.clear();
        _searchCandidates = const [];
        _errorMessage = null;
      });
      return;
    }

    final previous = findLatestWorkoutByExercise(
      widget.workoutHistory,
      trimmed,
    );
    final preset = findExercisePresetByName(trimmed);
    final isCardio =
        previous?.isCardio ??
        preset?.isCardio ??
        inferIsCardioExercise(trimmed);
    final isBodyweight = isCardio
        ? false
        : (previous?.isBodyweight ??
              preset?.isBodyweight ??
              inferIsBodyweightExercise(trimmed));
    final initialWeight = previous != null
        ? previous.weight
        : (isBodyweight ? 0.0 : _defaultWeight);

    final draft = _DraftExercise(
      exerciseName: trimmed,
      previousWorkout: previous,
      isBodyweight: isBodyweight,
      isCardio: isCardio,
      weight: initialWeight,
      reps: previous?.reps ?? _defaultReps,
      sets: previous?.sets ?? _defaultSets,
      rir: previous?.rir ?? _defaultRir,
      durationMinutes:
          previous?.durationMinutes ?? defaultCardioDurationMinutes,
      distanceKm: previous?.distanceKm,
    );

    setState(() {
      _selectedItems.add(draft);
      _expandedIndex = _selectedItems.length - 1;
      _searchController.clear();
      _searchCandidates = const [];
      _errorMessage = null;
      if (preset != null) {
        _selectedBodyPart = preset.bodyPart;
      }
    });
  }

  /// プリセットチップのタップ: 未選択なら追加、選択中なら解除する。
  void _togglePresetExercise(String exerciseName) {
    final existingIndex = _selectedItems.indexWhere(
      (item) => item.exerciseName == exerciseName,
    );
    if (existingIndex >= 0) {
      _removeDraftAt(existingIndex);
      return;
    }
    _addExerciseToDraft(exerciseName);
  }

  void _removeDraftAt(int index) {
    if (index < 0 || index >= _selectedItems.length) {
      return;
    }
    final removed = _selectedItems.removeAt(index);
    removed.dispose();
    setState(() {
      _errorMessage = null;
      if (_selectedItems.isEmpty) {
        _expandedIndex = -1;
      } else if (_expandedIndex >= _selectedItems.length) {
        _expandedIndex = _selectedItems.length - 1;
      } else if (_expandedIndex == index) {
        _expandedIndex = index < _selectedItems.length
            ? index
            : _selectedItems.length - 1;
      } else if (_expandedIndex > index) {
        _expandedIndex -= 1;
      }
    });
  }

  void _stepDraftWeight(_DraftExercise draft, double delta) {
    final current = double.tryParse(draft.weightController.text.trim()) ?? 0.0;
    final rawNext = current + delta;
    // 2.5kg 刻みの浮動小数点誤差を防ぐため小数第1位で丸める
    final clamped = rawNext < 0.0 ? 0.0 : (rawNext * 10).round() / 10.0;
    setState(() {
      _errorMessage = null;
      draft.weightController.text = formatWorkoutNumber(clamped);
    });
  }

  void _stepDraftInt(
    TextEditingController controller,
    int delta, {
    required int min,
  }) {
    final current = int.tryParse(controller.text.trim()) ?? min;
    final next = current + delta;
    final clamped = next < min ? min : next;
    setState(() {
      _errorMessage = null;
      controller.text = clamped.toString();
    });
  }

  /// 有酸素距離を 0.5km 刻みで増減する（0以下は空欄＝未入力に戻す）。
  void _stepDraftDistance(_DraftExercise draft, double delta) {
    final current = double.tryParse(draft.distanceController.text.trim()) ?? 0.0;
    final rawNext = current + delta;
    final rounded = rawNext <= 0.0 ? 0.0 : (rawNext * 10).round() / 10.0;
    setState(() {
      _errorMessage = null;
      draft.distanceController.text = rounded > 0
          ? formatWorkoutNumber(rounded)
          : '';
    });
  }

  /// 選択中リストの入力値を検証し、確定用のデータ一覧を構築する。
  List<_ValidatedExercise>? _validateDrafts() {
    // 検索欄に自由入力したまま「保存」を押した場合も1種目として取り込む
    if (_selectedItems.isEmpty && _searchController.text.trim().isNotEmpty) {
      _addExerciseToDraft(_searchController.text.trim());
    }

    if (_selectedItems.isEmpty) {
      setState(() {
        _errorMessage = '種目を1つ以上選択または入力してください';
      });
      return null;
    }

    final validated = <_ValidatedExercise>[];
    for (var i = 0; i < _selectedItems.length; i++) {
      final draft = _selectedItems[i];
      if (draft.isCardio) {
        final duration = int.tryParse(draft.durationController.text.trim());
        final rawDistance = draft.distanceController.text.trim();
        final parsedDistance = rawDistance.isEmpty
            ? null
            : double.tryParse(rawDistance);

        if (duration == null || duration <= 0) {
          setState(() {
            _expandedIndex = i;
            _errorMessage = '${draft.exerciseName}の時間は 1 以上の整数（分）で入力してください';
          });
          return null;
        }
        if (rawDistance.isNotEmpty &&
            (parsedDistance == null || parsedDistance < 0)) {
          setState(() {
            _expandedIndex = i;
            _errorMessage = '${draft.exerciseName}の距離は 0 以上の数値で入力してください';
          });
          return null;
        }

        validated.add(
          _ValidatedExercise(
            exerciseName: draft.exerciseName,
            weight: 0.0,
            reps: 0,
            sets: 0,
            rir: 0,
            isBodyweight: false,
            isCardio: true,
            durationMinutes: duration,
            distanceKm: (parsedDistance != null && parsedDistance > 0)
                ? parsedDistance
                : null,
          ),
        );
        continue;
      }

      final rawWeight = draft.weightController.text.trim();
      // 自重種目は重量入力を任意とし、空欄なら 0kg（追加重量なし）として扱う
      final weight = (draft.isBodyweight && rawWeight.isEmpty)
          ? 0.0
          : double.tryParse(rawWeight);
      final reps = int.tryParse(draft.repsController.text.trim());
      final sets = int.tryParse(draft.setsController.text.trim());
      final rir = int.tryParse(draft.rirController.text.trim());

      if (weight == null || weight < 0) {
        setState(() {
          _expandedIndex = i;
          _errorMessage = '${draft.exerciseName}の重量は 0 以上の数値で入力してください';
        });
        return null;
      }
      if (reps == null || reps <= 0) {
        setState(() {
          _expandedIndex = i;
          _errorMessage = '${draft.exerciseName}の回数は 1 以上の整数で入力してください';
        });
        return null;
      }
      if (sets == null || sets <= 0) {
        setState(() {
          _expandedIndex = i;
          _errorMessage = '${draft.exerciseName}のセット数は 1 以上の整数で入力してください';
        });
        return null;
      }
      if (rir == null || rir < 0) {
        setState(() {
          _expandedIndex = i;
          _errorMessage = '${draft.exerciseName}のRIRは 0 以上の整数で入力してください';
        });
        return null;
      }

      validated.add(
        _ValidatedExercise(
          exerciseName: draft.exerciseName,
          weight: weight,
          reps: reps,
          sets: sets,
          rir: rir,
          isBodyweight: draft.isBodyweight,
        ),
      );
    }

    return validated;
  }

  Future<String?> _persistMenuIfRequested(
    List<_ValidatedExercise> items, {
    required bool requireName,
  }) async {
    if (!requireName) {
      return null;
    }
    final menuName = _menuNameController.text.trim();
    if (menuName.isEmpty) {
      setState(() {
        _errorMessage = '保存するメニュー名を入力してください';
      });
      return '';
    }

    final newMenu = WorkoutMenu(
      name: menuName,
      exercises: items
          .map(
            (e) => WorkoutMenuExercise(
              exerciseName: e.exerciseName,
              weight: e.weight,
              reps: e.reps,
              sets: e.sets,
              rir: e.rir,
              isBodyweight: e.isBodyweight,
              isCardio: e.isCardio,
              durationMinutes: e.durationMinutes,
              distanceKm: e.distanceKm,
            ),
          )
          .toList(),
    );

    final updatedMenus = [..._savedMenus, newMenu];
    await _menuStorage.saveMenus(updatedMenus);
    if (mounted) {
      setState(() {
        _savedMenus = updatedMenus;
      });
    }
    return menuName;
  }

  Future<void> _submitComposed() async {
    final validated = _validateDrafts();
    if (validated == null) {
      return;
    }

    String? savedMenuName;
    if (_saveAsMenu) {
      final result = await _persistMenuIfRequested(
        validated,
        requireName: true,
      );
      if (result == '') {
        return;
      }
      savedMenuName = result;
    }

    final workouts = <Workout>[];
    for (var i = 0; i < validated.length; i++) {
      final item = validated[i];
      workouts.add(
        Workout(
          exerciseName: item.exerciseName,
          weight: item.weight,
          reps: item.reps,
          sets: item.sets,
          rir: item.rir,
          isBodyweight: item.isBodyweight,
          isCardio: item.isCardio,
          durationMinutes: item.durationMinutes,
          distanceKm: item.distanceKm,
          date: _buildRecordDateTime(offsetSeconds: i),
          status: _status,
        ),
      );
    }

    if (!mounted) {
      return;
    }
    Navigator.pop(
      context,
      WorkoutComposerResult(
        workouts: workouts,
        savedMenuName: savedMenuName,
      ),
    );
  }

  /// 今日の記録には追加せず、保存済みメニューだけを登録してメニュータブへ戻る。
  Future<void> _saveMenuOnly() async {
    final validated = _validateDrafts();
    if (validated == null) {
      return;
    }

    final savedName = await _persistMenuIfRequested(
      validated,
      requireName: true,
    );
    if (!mounted || savedName == null || savedName.isEmpty) {
      return;
    }

    setState(() {
      _menuNameController.clear();
      _saveAsMenu = false;
      _errorMessage = null;
      _activeTab = WorkoutComposerTab.savedMenus;
    });
  }

  void _selectSavedMenu(WorkoutMenu menu, WorkoutStatus status) {
    final workouts = <Workout>[];
    for (var i = 0; i < menu.exercises.length; i++) {
      final exercise = menu.exercises[i];
      workouts.add(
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
          date: _buildRecordDateTime(offsetSeconds: i),
          status: status,
        ),
      );
    }

    Navigator.pop(
      context,
      WorkoutComposerResult(
        workouts: workouts,
        expandedMenuName: menu.name,
      ),
    );
  }

  Future<void> _deleteSavedMenu(int index) async {
    if (index < 0 || index >= _savedMenus.length) {
      return;
    }
    final updated = List<WorkoutMenu>.from(_savedMenus)..removeAt(index);
    await _menuStorage.saveMenus(updated);
    if (!mounted) {
      return;
    }
    setState(() {
      _savedMenus = updated;
    });
  }

  double _totalSelectedVolume() {
    var total = 0.0;
    for (final item in _selectedItems) {
      final vol = item.currentEffectiveVolume(widget.bodyWeight.weightKg);
      if (vol != null) {
        total += vol;
      }
    }
    return total;
  }

  int _totalSelectedCardioMinutes() {
    var total = 0;
    for (final item in _selectedItems) {
      if (!item.isCardio) {
        continue;
      }
      final minutes = item.currentDurationMinutes();
      if (minutes != null) {
        total += minutes;
      }
    }
    return total;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // ドラッグハンドル
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 8),

              // ヘッダー
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _activeTab == WorkoutComposerTab.compose
                            ? 'トレーニングを追加'
                            : '保存済みメニュー',
                        style: textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                      tooltip: '閉じる',
                    ),
                  ],
                ),
              ),

              // モーダル内タブ切替（種目を組む / 保存済みメニュー）
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.cardSurface,
                    borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
                    border: Border.all(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Row(
                    children: [
                      _SheetSegmentButton(
                        buttonKey: const Key('composer_tab_compose'),
                        label: '種目を組む',
                        selected: _activeTab == WorkoutComposerTab.compose,
                        onTap: () {
                          setState(() {
                            _activeTab = WorkoutComposerTab.compose;
                            _errorMessage = null;
                          });
                        },
                      ),
                      _SheetSegmentButton(
                        buttonKey: const Key('composer_tab_menus'),
                        label: '保存済みメニュー (${_savedMenus.length})',
                        selected: _activeTab == WorkoutComposerTab.savedMenus,
                        onTap: () {
                          setState(() {
                            _activeTab = WorkoutComposerTab.savedMenus;
                            _errorMessage = null;
                          });
                        },
                      ),
                    ],
                  ),
                ),
              ),

              // タブ本体
              Flexible(
                child: _activeTab == WorkoutComposerTab.compose
                    ? _buildComposeTab()
                    : _buildSavedMenusTab(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildComposeTab() {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 実績 / 予定 切替
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        key: const Key('sheet_status_done'),
                        label: const Center(child: Text('実績として記録')),
                        selected: _status == WorkoutStatus.done,
                        onSelected: (_) {
                          setState(() {
                            _status = WorkoutStatus.done;
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ChoiceChip(
                        key: const Key('sheet_status_planned'),
                        label: const Center(child: Text('予定として登録')),
                        selected: _status == WorkoutStatus.planned,
                        onSelected: (_) {
                          setState(() {
                            _status = WorkoutStatus.planned;
                          });
                        },
                      ),
                    ),
                  ],
                ),
                if (_status == WorkoutStatus.planned) ...[
                  const SizedBox(height: 6),
                  Text(
                    '予定登録はタップで実績入力へ切り替えられます（経験値は実績記録時に加算）',
                    style: textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 12),

                // 種目検索・自由入力欄
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('exercise_search_field'),
                        controller: _searchController,
                        onChanged: _onSearchChanged,
                        onSubmitted: _addExerciseToDraft,
                        decoration: InputDecoration(
                          hintText: '種目を検索または自由入力',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _searchController.text.isNotEmpty
                              ? IconButton(
                                  tooltip: 'クリア',
                                  onPressed: () {
                                    setState(() {
                                      _searchController.clear();
                                      _searchCandidates = const [];
                                    });
                                  },
                                  icon: const Icon(Icons.close),
                                )
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      key: const Key('add_custom_exercise_button'),
                      onPressed: () =>
                          _addExerciseToDraft(_searchController.text),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                      ),
                      child: const Text('追加'),
                    ),
                  ],
                ),

                // 検索候補ドロップダウン
                if (_searchCandidates.isNotEmpty)
                  Card(
                    key: const Key('exercise_search_candidates'),
                    margin: const EdgeInsets.only(top: 8),
                    child: Column(
                      children: _searchCandidates.map((name) {
                        final prev = findLatestWorkoutByExercise(
                          widget.workoutHistory,
                          name,
                        );
                        return ListTile(
                          dense: true,
                          leading: Icon(
                            prev != null
                                ? Icons.history
                                : (inferIsCardioExercise(name)
                                      ? Icons.directions_run_rounded
                                      : Icons.fitness_center),
                            size: 18,
                            color: colorScheme.primary,
                          ),
                          title: Text(name),
                          subtitle: prev != null
                              ? Text(
                                  '前回: ${formatWorkoutSpec(weight: prev.weight, reps: prev.reps, sets: prev.sets, isBodyweight: prev.isBodyweight, isCardio: prev.isCardio, durationMinutes: prev.durationMinutes, distanceKm: prev.distanceKm)}',
                                )
                              : null,
                          trailing: const Icon(Icons.add_circle_outline, size: 18),
                          onTap: () => _addExerciseToDraft(name),
                        );
                      }).toList(),
                    ),
                  ),

                // 最近やった種目
                if (_recentWorkouts.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Column(
                    key: const Key('recent_workouts_section'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('最近やった種目', style: textTheme.bodySmall),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: _recentWorkouts.map((workout) {
                          return ActionChip(
                            avatar: const Icon(Icons.history, size: 16),
                            label: Text(workout.exerciseName),
                            onPressed: () =>
                                _addExerciseToDraft(workout.exerciseName),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ],

                // 部位別プリセット（複数タップで組み合わせ可能）
                const SizedBox(height: 12),
                _buildBodyPartPresetsSection(),

                // 選択中リスト（各アイテムで重量・回数・セット・RIR を調整）
                const SizedBox(height: 16),
                _buildSelectedExercisesSection(),

                // メニューとして保存オプション
                if (_selectedItems.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CheckboxListTile(
                            key: const Key('save_as_menu_checkbox'),
                            value: _saveAsMenu,
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(
                              'この組み合わせをメニューとして保存',
                              style: textTheme.bodyMedium,
                            ),
                            onChanged: (value) {
                              setState(() {
                                _saveAsMenu = value ?? false;
                                _errorMessage = null;
                              });
                            },
                          ),
                          if (_saveAsMenu) ...[
                            TextField(
                              key: const Key('menu_name_field'),
                              controller: _menuNameController,
                              onChanged: (_) =>
                                  setState(() => _errorMessage = null),
                              decoration: const InputDecoration(
                                hintText: 'メニュー名（例：胸・肩の日）',
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                key: const Key('save_menu_only_button'),
                                onPressed: _saveMenuOnly,
                                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                                label: const Text('メニューのみ保存'),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],

                if (_errorMessage != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _errorMessage!,
                    key: const Key('workout_error_message'),
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.error,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),

        // 下部固定の保存ボタン
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          decoration: BoxDecoration(
            color: AppColors.background,
            border: Border(
              top: BorderSide(
                color: colorScheme.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
          ),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('save_workout_button'),
              onPressed: _submitComposed,
              icon: Icon(
                _status == WorkoutStatus.planned
                    ? Icons.event_note_rounded
                    : Icons.check,
              ),
              label: Text(_buildSubmitButtonLabel()),
            ),
          ),
        ),
      ],
    );
  }

  String _buildSubmitButtonLabel() {
    final count = _selectedItems.length;
    if (_status == WorkoutStatus.planned) {
      return count > 1 ? '予定として登録（$count種目）' : '予定として登録';
    }
    return count > 1 ? '実績を記録（$count種目）' : '保存';
  }

  Widget _buildBodyPartPresetsSection() {
    final textTheme = Theme.of(context).textTheme;
    final presets = presetsForBodyPart(_selectedBodyPart);
    final selectedNames = _selectedItems.map((e) => e.exerciseName).toSet();

    return Column(
      key: const Key('body_part_presets_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('部位別プリセット（タップで組み合わせ）', style: textTheme.bodySmall),
        const SizedBox(height: 6),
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
            final isSelected = selectedNames.contains(preset.name);
            return ChoiceChip(
              label: Text(preset.name),
              selected: isSelected,
              onSelected: (_) => _togglePresetExercise(preset.name),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildSelectedExercisesSection() {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final totalVol = _totalSelectedVolume();
    final totalCardioMinutes = _totalSelectedCardioMinutes();
    final hasStrength = _selectedItems.any((item) => !item.isCardio);
    final hasCardio = _selectedItems.any((item) => item.isCardio);

    final totalHeaderLabel = (hasStrength && hasCardio)
        ? '${formatWorkoutNumber(totalVol)} kg・$totalCardioMinutes分'
        : (hasCardio
              ? '合計 $totalCardioMinutes分'
              : '合計 ${formatWorkoutNumber(totalVol)} kg');

    return Column(
      key: const Key('selected_exercises_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              '選択中の種目（${_selectedItems.length}件）',
              style: textTheme.titleSmall,
            ),
            const Spacer(),
            if (_selectedItems.isNotEmpty)
              Text(
                totalHeaderLabel,
                key: const Key('composer_total_volume_text'),
                style: textTheme.titleSmall?.copyWith(
                  color: hasCardio && !hasStrength
                      ? AppColors.expBar
                      : AppColors.protein,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (_selectedItems.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.cardSurface,
              borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: Text(
              '上の部位別プリセットをタップするか、種目名を入力して追加してください',
              style: textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          )
        else
          for (var i = 0; i < _selectedItems.length; i++) ...[
            _buildSelectedExerciseCard(i, _selectedItems[i]),
            if (i < _selectedItems.length - 1) const SizedBox(height: 10),
          ],
      ],
    );
  }

  Widget _buildSelectedExerciseCard(int index, _DraftExercise draft) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final isExpanded = index == _expandedIndex;
    final vol = draft.currentEffectiveVolume(widget.bodyWeight.weightKg);
    final totalReps = draft.currentTotalReps();
    final parsedDuration = draft.currentDurationMinutes();
    final parsedDistance = draft.currentDistanceKm();
    final parsedReps = int.tryParse(draft.repsController.text.trim());
    final parsedSets = int.tryParse(draft.setsController.text.trim());
    final calorieEst = draft.isCardio
        ? (parsedDuration != null
              ? estimateCardioCalories(
                  exerciseName: draft.exerciseName,
                  durationMinutes: parsedDuration,
                  bodyWeight: widget.bodyWeight,
                )
              : null)
        : ((parsedReps != null &&
                  parsedReps > 0 &&
                  parsedSets != null &&
                  parsedSets > 0)
              ? estimateExerciseCalories(
                  exerciseName: draft.exerciseName,
                  reps: parsedReps,
                  sets: parsedSets,
                  bodyWeight: widget.bodyWeight,
                )
              : null);
    final parsedWeight =
        double.tryParse(draft.weightController.text.trim()) ?? 0.0;
    final summarySpec = draft.isCardio
        ? formatCardioSpec(
            durationMinutes: parsedDuration ?? 0,
            distanceKm: parsedDistance,
          )
        : (draft.isBodyweight
              ? '${parsedWeight > 0 ? '自重+${formatWorkoutNumber(parsedWeight)}kg' : '自重'} × '
                    '${draft.repsController.text}回 × ${draft.setsController.text}セット / '
                    'RIR ${draft.rirController.text}'
              : '${draft.weightController.text}kg × '
                    '${draft.repsController.text}回 × '
                    '${draft.setsController.text}セット / '
                    'RIR ${draft.rirController.text}');

    return Card(
      key: Key('selected_exercise_card_$index'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () {
              setState(() {
                _expandedIndex = isExpanded ? -1 : index;
              });
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
              child: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${index + 1}',
                      style: textTheme.labelSmall?.copyWith(
                        color: colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                draft.exerciseName,
                                style: textTheme.titleSmall,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (draft.isCardio) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.expBar.withValues(
                                    alpha: 0.16,
                                  ),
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
                            ] else if (draft.isBodyweight) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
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
                          ],
                        ),
                        Text(summarySpec, style: textTheme.bodySmall),
                      ],
                    ),
                  ),
                  Icon(
                    isExpanded ? Icons.expand_less : Icons.expand_more,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  IconButton(
                    key: Key('remove_selected_exercise_$index'),
                    onPressed: () => _removeDraftAt(index),
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: '削除',
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
          ),
          if (isExpanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Divider(height: 14),
                  if (draft.previousWorkout != null) ...[
                    _PreviousRecordStrip(
                      previous: draft.previousWorkout!,
                      onApply: () {
                        setState(() {
                          draft.applyPrevious(draft.previousWorkout!);
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (draft.isCardio) ...[
                    SwitchListTile(
                      key: const Key('cardio_toggle'),
                      value: draft.isCardio,
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        '有酸素運動（時間・距離で記録）',
                        style: textTheme.bodyMedium,
                      ),
                      onChanged: (value) {
                        setState(() {
                          draft.isCardio = value;
                          _errorMessage = null;
                          if (!value) {
                            if (draft.repsController.text.trim().isEmpty ||
                                draft.repsController.text.trim() == '0') {
                              draft.repsController.text =
                                  _defaultReps.toString();
                            }
                            if (draft.setsController.text.trim().isEmpty ||
                                draft.setsController.text.trim() == '0') {
                              draft.setsController.text =
                                  _defaultSets.toString();
                            }
                            if (draft.weightController.text.trim().isEmpty) {
                              draft.weightController.text = formatWorkoutNumber(
                                _defaultWeight,
                              );
                            }
                          }
                        });
                      },
                    ),
                    _SheetNumberStepperRow(
                      label: '時間',
                      helperText: '5分刻み（直接入力可）',
                      suffixText: '分',
                      controller: draft.durationController,
                      allowDecimal: false,
                      fieldKey: const Key('duration_field'),
                      decrementKey: const Key('duration_decrement'),
                      incrementKey: const Key('duration_increment'),
                      onDecrement: () =>
                          _stepDraftInt(draft.durationController, -5, min: 1),
                      onIncrement: () =>
                          _stepDraftInt(draft.durationController, 5, min: 1),
                      onChanged: (_) => setState(() => _errorMessage = null),
                    ),
                    const SizedBox(height: 10),
                    _SheetNumberStepperRow(
                      label: '距離（任意）',
                      helperText: '空欄でもOK（0.5km刻み）',
                      suffixText: 'km',
                      controller: draft.distanceController,
                      allowDecimal: true,
                      fieldKey: const Key('distance_field'),
                      decrementKey: const Key('distance_decrement'),
                      incrementKey: const Key('distance_increment'),
                      onDecrement: () => _stepDraftDistance(draft, -0.5),
                      onIncrement: () => _stepDraftDistance(draft, 0.5),
                      onChanged: (_) => setState(() => _errorMessage = null),
                    ),
                  ] else ...[
                    SwitchListTile(
                      key: const Key('bodyweight_toggle'),
                      value: draft.isBodyweight,
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        '自重種目（重量入力を任意にする）',
                        style: textTheme.bodyMedium,
                      ),
                      onChanged: (value) {
                        setState(() {
                          draft.isBodyweight = value;
                          _errorMessage = null;
                          if (value) {
                            final currentW = double.tryParse(
                              draft.weightController.text.trim(),
                            );
                            if (currentW == _defaultWeight) {
                              draft.weightController.text = '0';
                            }
                          } else if (draft.weightController.text
                              .trim()
                              .isEmpty) {
                            draft.weightController.text = formatWorkoutNumber(
                              _defaultWeight,
                            );
                          }
                        });
                      },
                    ),
                    SwitchListTile(
                      key: const Key('cardio_toggle'),
                      value: draft.isCardio,
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        '有酸素運動（時間・距離で記録）',
                        style: textTheme.bodyMedium,
                      ),
                      onChanged: (value) {
                        setState(() {
                          draft.isCardio = value;
                          if (value) {
                            draft.isBodyweight = false;
                            if (draft.durationController.text.trim().isEmpty) {
                              draft.durationController.text =
                                  defaultCardioDurationMinutes.toString();
                            }
                          }
                          _errorMessage = null;
                        });
                      },
                    ),
                    _SheetNumberStepperRow(
                      label: draft.isBodyweight ? '追加重量（任意）' : '重量',
                      helperText: draft.isBodyweight
                          ? '空欄または0kgで自重のみ'
                          : '2.5kg刻み',
                      suffixText: 'kg',
                      controller: draft.weightController,
                      allowDecimal: true,
                      fieldKey: const Key('weight_field'),
                      decrementKey: const Key('weight_decrement'),
                      incrementKey: const Key('weight_increment'),
                      onDecrement: () => _stepDraftWeight(draft, -2.5),
                      onIncrement: () => _stepDraftWeight(draft, 2.5),
                      onChanged: (_) => setState(() => _errorMessage = null),
                    ),
                    const SizedBox(height: 10),
                    _SheetNumberStepperRow(
                      label: '回数',
                      helperText: '1回刻み',
                      suffixText: '回',
                      controller: draft.repsController,
                      allowDecimal: false,
                      fieldKey: const Key('reps_field'),
                      decrementKey: const Key('reps_decrement'),
                      incrementKey: const Key('reps_increment'),
                      onDecrement: () =>
                          _stepDraftInt(draft.repsController, -1, min: 1),
                      onIncrement: () =>
                          _stepDraftInt(draft.repsController, 1, min: 1),
                      onChanged: (_) => setState(() => _errorMessage = null),
                    ),
                    const SizedBox(height: 10),
                    _SheetNumberStepperRow(
                      label: 'セット数',
                      helperText: '1セット刻み',
                      suffixText: 'セット',
                      controller: draft.setsController,
                      allowDecimal: false,
                      fieldKey: const Key('sets_field'),
                      decrementKey: const Key('sets_decrement'),
                      incrementKey: const Key('sets_increment'),
                      onDecrement: () =>
                          _stepDraftInt(draft.setsController, -1, min: 1),
                      onIncrement: () =>
                          _stepDraftInt(draft.setsController, 1, min: 1),
                      onChanged: (_) => setState(() => _errorMessage = null),
                    ),
                    const SizedBox(height: 10),
                    _SheetNumberStepperRow(
                      label: '余裕（RIR）',
                      helperText: '0=限界',
                      suffixText: '回余裕',
                      controller: draft.rirController,
                      allowDecimal: false,
                      fieldKey: const Key('rir_field'),
                      decrementKey: const Key('rir_decrement'),
                      incrementKey: const Key('rir_increment'),
                      onDecrement: () =>
                          _stepDraftInt(draft.rirController, -1, min: 0),
                      onIncrement: () =>
                          _stepDraftInt(draft.rirController, 1, min: 0),
                      onChanged: (_) => setState(() => _errorMessage = null),
                    ),
                  ],
                  if (vol != null) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Text(
                          draft.isBodyweight ? '合計回数 / 推定負荷' : 'この種目のボリューム',
                          style: textTheme.bodySmall,
                        ),
                        const Spacer(),
                        Text(
                          draft.isBodyweight && totalReps != null
                              ? '$totalReps回（推定 ${formatWorkoutNumber(vol)} kg）'
                              : '${formatWorkoutNumber(vol)} kg',
                          style: textTheme.titleSmall?.copyWith(
                            color: AppColors.protein,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (calorieEst != null) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          draft.isCardio
                              ? '推定消費（METs ${calorieEst.mets.toStringAsFixed(1)}・${widget.bodyWeight.noteLabel}）'
                              : '推定消費（${widget.bodyWeight.noteLabel}）',
                          style: textTheme.labelSmall,
                        ),
                        const Spacer(),
                        Text(
                          '約 ${calorieEst.roundedCalories} kcal',
                          key: const Key('draft_calories_preview_text'),
                          style: textTheme.labelLarge?.copyWith(
                            color: AppColors.calories,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSavedMenusTab() {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: _savedMenus.isEmpty
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(20, 28, 20, 28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.list_alt_rounded,
                        size: 36,
                        color: colorScheme.primary.withValues(alpha: 0.7),
                      ),
                      const SizedBox(height: 10),
                      Text('まだ保存済みメニューがありません', style: textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        '「種目を組む」タブでプリセットを組み合わせて保存できます',
                        style: textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  itemCount: _savedMenus.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final menu = _savedMenus[index];
                    return Card(
                      key: Key('saved_menu_card_$index'),
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    menu.name,
                                    style: textTheme.titleMedium,
                                  ),
                                ),
                                IconButton(
                                  key: Key('delete_saved_menu_$index'),
                                  onPressed: () => _deleteSavedMenu(index),
                                  icon: Icon(
                                    Icons.delete_outline,
                                    size: 20,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                  tooltip: 'メニューを削除',
                                  visualDensity: VisualDensity.compact,
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            for (final exercise in menu.exercises)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  exercise.isCardio
                                      ? '・${exercise.exerciseName}  '
                                            '${formatWorkoutSpec(weight: exercise.weight, reps: exercise.reps, sets: exercise.sets, isCardio: true, durationMinutes: exercise.durationMinutes, distanceKm: exercise.distanceKm)}'
                                      : '・${exercise.exerciseName}  '
                                            '${formatWorkoutSpec(weight: exercise.weight, reps: exercise.reps, sets: exercise.sets, isBodyweight: exercise.isBodyweight)} / '
                                            'RIR ${exercise.rir}',
                                  style: textTheme.bodySmall,
                                ),
                              ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    key: Key('menu_add_planned_$index'),
                                    onPressed: () => _selectSavedMenu(
                                      menu,
                                      WorkoutStatus.planned,
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 12,
                                      ),
                                    ),
                                    child: const Text('予定として追加'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: FilledButton(
                                    key: Key('menu_start_actual_$index'),
                                    onPressed: () => _selectSavedMenu(
                                      menu,
                                      WorkoutStatus.done,
                                    ),
                                    style: FilledButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 12,
                                      ),
                                    ),
                                    child: const Text('このメニューで開始'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          decoration: BoxDecoration(
            color: AppColors.background,
            border: Border(
              top: BorderSide(
                color: colorScheme.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
          ),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('create_menu_in_sheet_button'),
              onPressed: () {
                setState(() {
                  _saveAsMenu = true;
                  _activeTab = WorkoutComposerTab.compose;
                  _errorMessage = null;
                });
              },
              icon: const Icon(Icons.add),
              label: const Text('種目を組んでメニューを作成'),
            ),
          ),
        ),
      ],
    );
  }
}

/// 予定種目の実績入力（予定値を初期値として表示）と、実績種目の編集を行うボトムシート。
class WorkoutEditSheet extends StatefulWidget {
  final Workout initialWorkout;
  final List<Workout> workoutHistory;
  final ResolvedBodyWeight bodyWeight;

  const WorkoutEditSheet({
    super.key,
    required this.initialWorkout,
    required this.workoutHistory,
    this.bodyWeight = const ResolvedBodyWeight.assumed(),
  });

  @override
  State<WorkoutEditSheet> createState() => _WorkoutEditSheetState();
}

class _WorkoutEditSheetState extends State<WorkoutEditSheet> {
  late final TextEditingController _exerciseController;
  late final TextEditingController _weightController;
  late final TextEditingController _repsController;
  late final TextEditingController _setsController;
  late final TextEditingController _rirController;
  late final TextEditingController _durationController;
  late final TextEditingController _distanceController;

  late bool _isBodyweight;
  late bool _isCardio;
  Workout? _previousWorkout;
  String? _errorMessage;

  bool get _isCompletingPlan => widget.initialWorkout.isPlanned;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialWorkout;
    _isCardio = initial.isCardio;
    _isBodyweight = initial.isCardio ? false : initial.isBodyweight;
    _exerciseController = TextEditingController(text: initial.exerciseName);
    _weightController = TextEditingController(
      text: formatWorkoutNumber(initial.weight),
    );
    _repsController = TextEditingController(
      text: (initial.reps > 0 ? initial.reps : 10).toString(),
    );
    _setsController = TextEditingController(
      text: (initial.sets > 0 ? initial.sets : 3).toString(),
    );
    _rirController = TextEditingController(text: initial.rir.toString());
    _durationController = TextEditingController(
      text: (initial.durationMinutes ?? defaultCardioDurationMinutes)
          .toString(),
    );
    _distanceController = TextEditingController(
      text: initial.distanceKm != null
          ? formatWorkoutNumber(initial.distanceKm!)
          : '',
    );

    _previousWorkout = findLatestWorkoutByExercise(
      widget.workoutHistory,
      initial.exerciseName,
      exclude: initial,
    );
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

  void _stepWeight(double delta) {
    final current = double.tryParse(_weightController.text.trim()) ?? 0.0;
    final rawNext = current + delta;
    final clamped = rawNext < 0.0 ? 0.0 : (rawNext * 10).round() / 10.0;
    setState(() {
      _errorMessage = null;
      _weightController.text = formatWorkoutNumber(clamped);
    });
  }

  void _stepDistance(double delta) {
    final current = double.tryParse(_distanceController.text.trim()) ?? 0.0;
    final rawNext = current + delta;
    final rounded = rawNext <= 0.0 ? 0.0 : (rawNext * 10).round() / 10.0;
    setState(() {
      _errorMessage = null;
      _distanceController.text = rounded > 0 ? formatWorkoutNumber(rounded) : '';
    });
  }

  void _stepInt(TextEditingController controller, int delta, {required int min}) {
    final current = int.tryParse(controller.text.trim()) ?? min;
    final next = current + delta;
    final clamped = next < min ? min : next;
    setState(() {
      _errorMessage = null;
      controller.text = clamped.toString();
    });
  }

  double? _currentVolume() {
    if (_isCardio) {
      return null;
    }
    final rawWeight = _weightController.text.trim();
    final weight = (_isBodyweight && rawWeight.isEmpty)
        ? 0.0
        : double.tryParse(rawWeight);
    final reps = int.tryParse(_repsController.text.trim());
    final sets = int.tryParse(_setsController.text.trim());
    if (weight == null ||
        weight < 0 ||
        reps == null ||
        reps <= 0 ||
        sets == null ||
        sets <= 0) {
      return null;
    }
    if (_isBodyweight) {
      final factor = resolveBodyweightFactor(_exerciseController.text.trim());
      return (widget.bodyWeight.weightKg * factor + weight) * reps * sets;
    }
    return weight * reps * sets;
  }

  _ValidatedExercise? _validate() {
    final name = _exerciseController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorMessage = '種目名を入力してください');
      return null;
    }

    if (_isCardio) {
      final duration = int.tryParse(_durationController.text.trim());
      final rawDistance = _distanceController.text.trim();
      final parsedDistance = rawDistance.isEmpty
          ? null
          : double.tryParse(rawDistance);

      if (duration == null || duration <= 0) {
        setState(() => _errorMessage = '時間は 1 以上の整数（分）で入力してください');
        return null;
      }
      if (rawDistance.isNotEmpty &&
          (parsedDistance == null || parsedDistance < 0)) {
        setState(() => _errorMessage = '距離は 0 以上の数値で入力してください');
        return null;
      }

      return _ValidatedExercise(
        exerciseName: name,
        weight: 0.0,
        reps: 0,
        sets: 0,
        rir: 0,
        isBodyweight: false,
        isCardio: true,
        durationMinutes: duration,
        distanceKm: (parsedDistance != null && parsedDistance > 0)
            ? parsedDistance
            : null,
      );
    }

    final rawWeight = _weightController.text.trim();
    final weight = (_isBodyweight && rawWeight.isEmpty)
        ? 0.0
        : double.tryParse(rawWeight);
    final reps = int.tryParse(_repsController.text.trim());
    final sets = int.tryParse(_setsController.text.trim());
    final rir = int.tryParse(_rirController.text.trim());

    if (weight == null || weight < 0) {
      setState(() => _errorMessage = '重量は 0 以上の数値で入力してください');
      return null;
    }
    if (reps == null || reps <= 0) {
      setState(() => _errorMessage = '回数は 1 以上の整数で入力してください');
      return null;
    }
    if (sets == null || sets <= 0) {
      setState(() => _errorMessage = 'セット数は 1 以上の整数で入力してください');
      return null;
    }
    if (rir == null || rir < 0) {
      setState(() => _errorMessage = 'RIR は 0 以上の整数で入力してください');
      return null;
    }

    return _ValidatedExercise(
      exerciseName: name,
      weight: weight,
      reps: reps,
      sets: sets,
      rir: rir,
      isBodyweight: _isBodyweight,
    );
  }

  void _savePrimary() {
    final validated = _validate();
    if (validated == null) {
      return;
    }

    if (_isCompletingPlan) {
      final completed = widget.initialWorkout
          .copyWith(
            exerciseName: validated.exerciseName,
            isBodyweight: validated.isBodyweight,
            isCardio: validated.isCardio,
          )
          .completeAsActual(
            weight: validated.weight,
            reps: validated.reps,
            sets: validated.sets,
            rir: validated.rir,
            isBodyweight: validated.isBodyweight,
            isCardio: validated.isCardio,
            durationMinutes: validated.durationMinutes,
            distanceKm: validated.distanceKm,
            clearDistanceKm: validated.isCardio && validated.distanceKm == null,
          );
      Navigator.pop(
        context,
        WorkoutEditResult(workout: completed, completedFromPlan: true),
      );
      return;
    }

    final updated = widget.initialWorkout.copyWith(
      exerciseName: validated.exerciseName,
      weight: validated.weight,
      reps: validated.reps,
      sets: validated.sets,
      rir: validated.rir,
      isBodyweight: validated.isBodyweight,
      isCardio: validated.isCardio,
      durationMinutes: validated.durationMinutes,
      distanceKm: validated.distanceKm,
      clearDistanceKm: validated.isCardio && validated.distanceKm == null,
    );
    Navigator.pop(
      context,
      WorkoutEditResult(workout: updated, completedFromPlan: false),
    );
  }

  void _updatePlanOnly() {
    final validated = _validate();
    if (validated == null) {
      return;
    }
    final updatedPlan = widget.initialWorkout.copyWith(
      exerciseName: validated.exerciseName,
      weight: validated.weight,
      reps: validated.reps,
      sets: validated.sets,
      rir: validated.rir,
      isBodyweight: validated.isBodyweight,
      isCardio: validated.isCardio,
      durationMinutes: validated.durationMinutes,
      distanceKm: validated.distanceKm,
      clearDistanceKm: validated.isCardio && validated.distanceKm == null,
      status: WorkoutStatus.planned,
    );
    Navigator.pop(
      context,
      WorkoutEditResult(workout: updatedPlan, completedFromPlan: false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;

    final initial = widget.initialWorkout;
    final plannedVolume = initial.plannedEffectiveVolume(
      bodyWeightKg: widget.bodyWeight.weightKg,
    );
    final currentVolume = _currentVolume();
    final liveGap = (plannedVolume != null && currentVolume != null)
        ? currentVolume - plannedVolume
        : null;
    final parsedReps = int.tryParse(_repsController.text.trim());
    final parsedSets = int.tryParse(_setsController.text.trim());
    final parsedDuration = int.tryParse(_durationController.text.trim());
    final parsedDistance = double.tryParse(_distanceController.text.trim());
    final currentDuration = (parsedDuration != null && parsedDuration > 0)
        ? parsedDuration
        : null;
    final plannedDuration = initial.plannedDuration;
    final plannedDistance = initial.plannedDistance;
    final liveDurationGap =
        (_isCardio && plannedDuration != null && currentDuration != null)
        ? currentDuration - plannedDuration
        : null;
    final currentTotalReps =
        (!_isCardio &&
            parsedReps != null &&
            parsedReps > 0 &&
            parsedSets != null &&
            parsedSets > 0)
        ? parsedReps * parsedSets
        : null;
    final plannedTotalReps = initial.plannedTotalReps;
    final liveRepsGap =
        (plannedTotalReps != null && currentTotalReps != null)
        ? currentTotalReps - plannedTotalReps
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

    final plannedWeight = initial.isPlanned
        ? initial.weight
        : initial.plannedWeight;
    final plannedReps = initial.isPlanned ? initial.reps : initial.plannedReps;
    final plannedSets = initial.isPlanned ? initial.sets : initial.plannedSets;

    final hasStrengthPlanBanner =
        !initial.isCardio &&
        plannedWeight != null &&
        plannedReps != null &&
        plannedSets != null &&
        plannedVolume != null;
    final hasCardioPlanBanner = initial.isCardio && plannedDuration != null;

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _isCompletingPlan
                            ? '実績を入力'
                            : (_isCardio ? '有酸素運動を編集' : '筋トレを編集'),
                        style: textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                      tooltip: '閉じる',
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 予定ターゲットバナー（予定から実績入力時、または予定由来の実績編集時）
                      if (hasStrengthPlanBanner || hasCardioPlanBanner) ...[
                        Container(
                          key: const Key('planned_target_banner'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.primaryContainer
                                .withValues(alpha: 0.45),
                            borderRadius:
                                BorderRadius.circular(AppTheme.buttonRadius),
                            border: Border.all(
                              color: colorScheme.primary.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.flag_outlined,
                                size: 18,
                                color: colorScheme.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  hasCardioPlanBanner
                                      ? '予定: ${formatCardioSpec(durationMinutes: plannedDuration, distanceKm: plannedDistance)}'
                                      : '予定: ${formatWorkoutSpec(weight: plannedWeight!, reps: plannedReps!, sets: plannedSets!, isBodyweight: initial.isBodyweight)}'
                                            '（${initial.isBodyweight ? '計${plannedReps * plannedSets}回 / 推定 ' : ''}${formatWorkoutNumber(plannedVolume!)} kg）',
                                  style: textTheme.titleSmall?.copyWith(
                                    color: colorScheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],

                      TextField(
                        key: const Key('edit_exercise_name_field'),
                        controller: _exerciseController,
                        onChanged: (_) => setState(() => _errorMessage = null),
                        decoration: const InputDecoration(
                          labelText: '種目名',
                        ),
                      ),

                      if (_previousWorkout != null) ...[
                        const SizedBox(height: 10),
                        _PreviousRecordStrip(
                          previous: _previousWorkout!,
                          onApply: () {
                            setState(() {
                              _isCardio = _previousWorkout!.isCardio;
                              _isBodyweight = _previousWorkout!.isBodyweight;
                              if (_previousWorkout!.isCardio) {
                                _durationController.text =
                                    (_previousWorkout!.durationMinutes ??
                                            defaultCardioDurationMinutes)
                                        .toString();
                                _distanceController.text =
                                    _previousWorkout!.distanceKm != null
                                    ? formatWorkoutNumber(
                                        _previousWorkout!.distanceKm!,
                                      )
                                    : '';
                              } else {
                                _weightController.text = formatWorkoutNumber(
                                  _previousWorkout!.weight,
                                );
                                _repsController.text =
                                    _previousWorkout!.reps.toString();
                                _setsController.text =
                                    _previousWorkout!.sets.toString();
                                _rirController.text =
                                    _previousWorkout!.rir.toString();
                              }
                            });
                          },
                        ),
                      ],

                      const SizedBox(height: 12),
                      Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            children: [
                              if (_isCardio) ...[
                                SwitchListTile(
                                  key: const Key('edit_cardio_toggle'),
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
                                const Divider(height: 12),
                                _SheetNumberStepperRow(
                                  label: '時間',
                                  helperText: '5分刻み（直接入力可）',
                                  suffixText: '分',
                                  controller: _durationController,
                                  allowDecimal: false,
                                  fieldKey: const Key('duration_field'),
                                  decrementKey: const Key('duration_decrement'),
                                  incrementKey: const Key('duration_increment'),
                                  onDecrement: () => _stepInt(
                                    _durationController,
                                    -5,
                                    min: 1,
                                  ),
                                  onIncrement: () => _stepInt(
                                    _durationController,
                                    5,
                                    min: 1,
                                  ),
                                  onChanged: (_) =>
                                      setState(() => _errorMessage = null),
                                ),
                                const Divider(height: 20),
                                _SheetNumberStepperRow(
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
                                  onChanged: (_) =>
                                      setState(() => _errorMessage = null),
                                ),
                              ] else ...[
                                SwitchListTile(
                                  key: const Key('edit_bodyweight_toggle'),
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
                                    });
                                  },
                                ),
                                const Divider(height: 12),
                                _SheetNumberStepperRow(
                                  label: _isBodyweight ? '追加重量（任意）' : '重量',
                                  helperText: _isBodyweight
                                      ? '空欄または0kgで自重のみ'
                                      : '2.5kg刻み',
                                  suffixText: 'kg',
                                  controller: _weightController,
                                  allowDecimal: true,
                                  fieldKey: const Key('weight_field'),
                                  decrementKey: const Key('weight_decrement'),
                                  incrementKey: const Key('weight_increment'),
                                  onDecrement: () => _stepWeight(-2.5),
                                  onIncrement: () => _stepWeight(2.5),
                                  onChanged: (_) =>
                                      setState(() => _errorMessage = null),
                                ),
                                const Divider(height: 20),
                                _SheetNumberStepperRow(
                                  label: '回数',
                                  helperText: '1回刻み',
                                  suffixText: '回',
                                  controller: _repsController,
                                  allowDecimal: false,
                                  fieldKey: const Key('reps_field'),
                                  decrementKey: const Key('reps_decrement'),
                                  incrementKey: const Key('reps_increment'),
                                  onDecrement: () =>
                                      _stepInt(_repsController, -1, min: 1),
                                  onIncrement: () =>
                                      _stepInt(_repsController, 1, min: 1),
                                  onChanged: (_) =>
                                      setState(() => _errorMessage = null),
                                ),
                                const Divider(height: 20),
                                _SheetNumberStepperRow(
                                  label: 'セット数',
                                  helperText: '1セット刻み',
                                  suffixText: 'セット',
                                  controller: _setsController,
                                  allowDecimal: false,
                                  fieldKey: const Key('sets_field'),
                                  decrementKey: const Key('sets_decrement'),
                                  incrementKey: const Key('sets_increment'),
                                  onDecrement: () =>
                                      _stepInt(_setsController, -1, min: 1),
                                  onIncrement: () =>
                                      _stepInt(_setsController, 1, min: 1),
                                  onChanged: (_) =>
                                      setState(() => _errorMessage = null),
                                ),
                                const Divider(height: 20),
                                _SheetNumberStepperRow(
                                  label: '余裕（RIR）',
                                  helperText: '0=限界',
                                  suffixText: '回余裕',
                                  controller: _rirController,
                                  allowDecimal: false,
                                  fieldKey: const Key('rir_field'),
                                  decrementKey: const Key('rir_decrement'),
                                  incrementKey: const Key('rir_increment'),
                                  onDecrement: () =>
                                      _stepInt(_rirController, -1, min: 0),
                                  onIncrement: () =>
                                      _stepInt(_rirController, 1, min: 0),
                                  onChanged: (_) =>
                                      setState(() => _errorMessage = null),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),

                      if (_isCardio && currentDuration != null) ...[
                        const SizedBox(height: 12),
                        Card(
                          margin: EdgeInsets.zero,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      _isCompletingPlan ? '今回の実施内容' : '実施内容',
                                      style: textTheme.titleSmall,
                                    ),
                                    const Spacer(),
                                    Text(
                                      formatCardioSpec(
                                        durationMinutes: currentDuration,
                                        distanceKm:
                                            (parsedDistance != null &&
                                                parsedDistance > 0)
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
                                if (liveDurationGap != null) ...[
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      Text('予定との差', style: textTheme.bodySmall),
                                      const Spacer(),
                                      Text(
                                        '${formatSignedWorkoutInt(liveDurationGap)}分',
                                        key: const Key('edit_gap_preview_text'),
                                        style: textTheme.titleSmall?.copyWith(
                                          color: liveDurationGap >= 0
                                              ? AppColors.expBar
                                              : AppColors.fat,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                                if (calorieEstimate != null) ...[
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      Text(
                                        '推定消費（METs ${calorieEstimate.mets.toStringAsFixed(1)}・${widget.bodyWeight.noteLabel}）',
                                        style: textTheme.bodySmall,
                                      ),
                                      const Spacer(),
                                      Text(
                                        '約 ${calorieEstimate.roundedCalories} kcal',
                                        key: const Key(
                                          'edit_calories_preview_text',
                                        ),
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
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      _isBodyweight
                                          ? (_isCompletingPlan
                                                ? '今回の実績（回数 / 推定負荷）'
                                                : '合計回数 / 推定負荷')
                                          : (_isCompletingPlan
                                                ? '今回の実績ボリューム'
                                                : 'ボリューム'),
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
                                if (liveGap != null) ...[
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      Text('予定との差', style: textTheme.bodySmall),
                                      const Spacer(),
                                      Text(
                                        _isBodyweight && liveRepsGap != null
                                            ? '${formatSignedWorkoutInt(liveRepsGap)}回（${formatSignedWorkoutNumber(liveGap)} kg）'
                                            : '${formatSignedWorkoutNumber(liveGap)} kg',
                                        key: const Key('edit_gap_preview_text'),
                                        style: textTheme.titleSmall?.copyWith(
                                          color: liveGap >= 0
                                              ? AppColors.expBar
                                              : AppColors.fat,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                                if (calorieEstimate != null) ...[
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      Text(
                                        '推定消費（${widget.bodyWeight.noteLabel}）',
                                        style: textTheme.bodySmall,
                                      ),
                                      const Spacer(),
                                      Text(
                                        '約 ${calorieEstimate.roundedCalories} kcal',
                                        key: const Key(
                                          'edit_calories_preview_text',
                                        ),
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
                        const SizedBox(height: 10),
                        Text(
                          _errorMessage!,
                          key: const Key('workout_error_message'),
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.error,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  border: Border(
                    top: BorderSide(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton.icon(
                      key: const Key('save_workout_button'),
                      onPressed: _savePrimary,
                      icon: const Icon(Icons.check),
                      label: Text(_isCompletingPlan ? '実績を記録' : '更新'),
                    ),
                    if (_isCompletingPlan) ...[
                      const SizedBox(height: 8),
                      OutlinedButton(
                        key: const Key('update_plan_button'),
                        onPressed: _updatePlanOnly,
                        child: const Text('予定のまま更新'),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DraftExercise {
  final String exerciseName;
  final Workout? previousWorkout;
  bool isBodyweight;
  bool isCardio;
  final TextEditingController weightController;
  final TextEditingController repsController;
  final TextEditingController setsController;
  final TextEditingController rirController;
  final TextEditingController durationController;
  final TextEditingController distanceController;

  _DraftExercise({
    required this.exerciseName,
    required this.previousWorkout,
    required this.isBodyweight,
    this.isCardio = false,
    required double weight,
    required int reps,
    required int sets,
    required int rir,
    int durationMinutes = defaultCardioDurationMinutes,
    double? distanceKm,
  }) : weightController = TextEditingController(
         text: formatWorkoutNumber(weight),
       ),
       repsController = TextEditingController(
         text: (reps > 0 ? reps : 10).toString(),
       ),
       setsController = TextEditingController(
         text: (sets > 0 ? sets : 3).toString(),
       ),
       rirController = TextEditingController(text: rir.toString()),
       durationController = TextEditingController(
         text: durationMinutes.toString(),
       ),
       distanceController = TextEditingController(
         text: distanceKm != null ? formatWorkoutNumber(distanceKm) : '',
       );

  void applyPrevious(Workout source) {
    isCardio = source.isCardio;
    isBodyweight = source.isCardio ? false : source.isBodyweight;
    if (source.isCardio) {
      durationController.text =
          (source.durationMinutes ?? defaultCardioDurationMinutes).toString();
      distanceController.text = source.distanceKm != null
          ? formatWorkoutNumber(source.distanceKm!)
          : '';
    } else {
      weightController.text = formatWorkoutNumber(source.weight);
      repsController.text = source.reps.toString();
      setsController.text = source.sets.toString();
      rirController.text = source.rir.toString();
    }
  }

  int? currentDurationMinutes() {
    if (!isCardio) {
      return null;
    }
    final parsed = int.tryParse(durationController.text.trim());
    if (parsed == null || parsed <= 0) {
      return null;
    }
    return parsed;
  }

  double? currentDistanceKm() {
    if (!isCardio) {
      return null;
    }
    final raw = distanceController.text.trim();
    if (raw.isEmpty) {
      return null;
    }
    final parsed = double.tryParse(raw);
    if (parsed == null || parsed <= 0) {
      return null;
    }
    return parsed;
  }

  int? currentTotalReps() {
    if (isCardio) {
      return null;
    }
    final reps = int.tryParse(repsController.text.trim());
    final sets = int.tryParse(setsController.text.trim());
    if (reps == null || reps <= 0 || sets == null || sets <= 0) {
      return null;
    }
    return reps * sets;
  }

  double? currentEffectiveVolume(double bodyWeightKg) {
    if (isCardio) {
      return null;
    }
    final rawWeight = weightController.text.trim();
    final weight = (isBodyweight && rawWeight.isEmpty)
        ? 0.0
        : double.tryParse(rawWeight);
    final reps = int.tryParse(repsController.text.trim());
    final sets = int.tryParse(setsController.text.trim());
    if (weight == null ||
        weight < 0 ||
        reps == null ||
        reps <= 0 ||
        sets == null ||
        sets <= 0) {
      return null;
    }
    if (isBodyweight) {
      final factor = resolveBodyweightFactor(exerciseName);
      return (bodyWeightKg * factor + weight) * reps * sets;
    }
    return weight * reps * sets;
  }

  void dispose() {
    weightController.dispose();
    repsController.dispose();
    setsController.dispose();
    rirController.dispose();
    durationController.dispose();
    distanceController.dispose();
  }
}

class _ValidatedExercise {
  final String exerciseName;
  final double weight;
  final int reps;
  final int sets;
  final int rir;
  final bool isBodyweight;
  final bool isCardio;
  final int? durationMinutes;
  final double? distanceKm;

  const _ValidatedExercise({
    required this.exerciseName,
    required this.weight,
    required this.reps,
    required this.sets,
    required this.rir,
    required this.isBodyweight,
    this.isCardio = false,
    this.durationMinutes,
    this.distanceKm,
  });
}

class _SheetSegmentButton extends StatelessWidget {
  final Key buttonKey;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SheetSegmentButton({
    required this.buttonKey,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Expanded(
      child: GestureDetector(
        key: buttonKey,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? colorScheme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: selected
                  ? colorScheme.onPrimary
                  : colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.bold,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}

class _PreviousRecordStrip extends StatelessWidget {
  final Workout previous;
  final VoidCallback onApply;

  const _PreviousRecordStrip({
    required this.previous,
    required this.onApply,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      key: const Key('previous_workout_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.history_rounded, size: 16, color: colorScheme.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '前回: ${formatWorkoutSpec(weight: previous.weight, reps: previous.reps, sets: previous.sets, isBodyweight: previous.isBodyweight, isCardio: previous.isCardio, durationMinutes: previous.durationMinutes, distanceKm: previous.distanceKm)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: onApply,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('前回値'),
          ),
        ],
      ),
    );
  }
}

class _SheetNumberStepperRow extends StatelessWidget {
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

  const _SheetNumberStepperRow({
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
            Text(label, style: textTheme.labelLarge),
            const Spacer(),
            Text(helperText, style: textTheme.labelSmall),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            IconButton.filledTonal(
              key: decrementKey,
              onPressed: onDecrement,
              tooltip: '$labelを減らす',
              icon: const Icon(Icons.remove),
              style: IconButton.styleFrom(
                minimumSize: const Size(44, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: fieldKey,
                controller: controller,
                onChanged: onChanged,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.numberWithOptions(
                  decimal: allowDecimal,
                ),
                style: textTheme.titleSmall,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  suffixText: suffixText,
                  suffixStyle: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              key: incrementKey,
              onPressed: onIncrement,
              tooltip: '$labelを増やす',
              icon: const Icon(Icons.add),
              style: IconButton.styleFrom(
                minimumSize: const Size(44, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

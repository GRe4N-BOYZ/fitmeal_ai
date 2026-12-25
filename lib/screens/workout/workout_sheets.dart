import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/workout.dart';
import '../../models/workout_menu.dart';
import '../../models/workout_menu_exercise.dart';
import '../../models/workout_preset.dart';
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

  const WorkoutComposerSheet({
    super.key,
    required this.workoutHistory,
    required this.targetDate,
    this.initialTab = WorkoutComposerTab.compose,
    this.initialStatus = WorkoutStatus.done,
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
    if (query.isEmpty) {
      return const [];
    }

    final normalized = query.toLowerCase();
    final seen = <String>{};
    final results = <String>[];

    for (final workout in _recentWorkouts) {
      final name = workout.exerciseName.trim();
      if (name.toLowerCase().contains(normalized) && seen.add(name)) {
        results.add(name);
      }
    }

    for (final preset in searchExercisePresets(query)) {
      if (seen.add(preset.name)) {
        results.add(preset.name);
      }
    }

    return results.take(6).toList();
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
    final initialWeight = previous != null
        ? previous.weight
        : ((preset?.isBodyweight ?? false) ? 0.0 : _defaultWeight);

    final draft = _DraftExercise(
      exerciseName: trimmed,
      previousWorkout: previous,
      weight: initialWeight,
      reps: previous?.reps ?? _defaultReps,
      sets: previous?.sets ?? _defaultSets,
      rir: previous?.rir ?? _defaultRir,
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
      final weight = double.tryParse(draft.weightController.text.trim());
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
      final vol = item.currentVolume();
      if (vol != null) {
        total += vol;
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
                            prev != null ? Icons.history : Icons.fitness_center,
                            size: 18,
                            color: colorScheme.primary,
                          ),
                          title: Text(name),
                          subtitle: prev != null
                              ? Text(
                                  '前回: ${formatWorkoutNumber(prev.weight)}kg × '
                                  '${prev.reps}回 × ${prev.sets}セット',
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
                '合計 ${formatWorkoutNumber(totalVol)} kg',
                key: const Key('composer_total_volume_text'),
                style: textTheme.titleSmall?.copyWith(color: AppColors.protein),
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
    final vol = draft.currentVolume();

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
                        Text(draft.exerciseName, style: textTheme.titleSmall),
                        Text(
                          '${draft.weightController.text}kg × '
                          '${draft.repsController.text}回 × '
                          '${draft.setsController.text}セット / '
                          'RIR ${draft.rirController.text}',
                          style: textTheme.bodySmall,
                        ),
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
                  _SheetNumberStepperRow(
                    label: '重量',
                    helperText: '2.5kg刻み',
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
                  if (vol != null) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Text('この種目のボリューム', style: textTheme.bodySmall),
                        const Spacer(),
                        Text(
                          '${formatWorkoutNumber(vol)} kg',
                          style: textTheme.titleSmall?.copyWith(
                            color: AppColors.protein,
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
                                  '・${exercise.exerciseName}  '
                                  '${formatWorkoutNumber(exercise.weight)}kg × '
                                  '${exercise.reps}回 × ${exercise.sets}セット / '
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

  const WorkoutEditSheet({
    super.key,
    required this.initialWorkout,
    required this.workoutHistory,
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

  Workout? _previousWorkout;
  String? _errorMessage;

  bool get _isCompletingPlan => widget.initialWorkout.isPlanned;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialWorkout;
    _exerciseController = TextEditingController(text: initial.exerciseName);
    _weightController = TextEditingController(
      text: formatWorkoutNumber(initial.weight),
    );
    _repsController = TextEditingController(text: initial.reps.toString());
    _setsController = TextEditingController(text: initial.sets.toString());
    _rirController = TextEditingController(text: initial.rir.toString());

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
    final weight = double.tryParse(_weightController.text.trim());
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
    return weight * reps * sets;
  }

  _ValidatedExercise? _validate() {
    final name = _exerciseController.text.trim();
    final weight = double.tryParse(_weightController.text.trim());
    final reps = int.tryParse(_repsController.text.trim());
    final sets = int.tryParse(_setsController.text.trim());
    final rir = int.tryParse(_rirController.text.trim());

    if (name.isEmpty) {
      setState(() => _errorMessage = '種目名を入力してください');
      return null;
    }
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
    );
  }

  void _savePrimary() {
    final validated = _validate();
    if (validated == null) {
      return;
    }

    if (_isCompletingPlan) {
      final completed = widget.initialWorkout
          .copyWith(exerciseName: validated.exerciseName)
          .completeAsActual(
            weight: validated.weight,
            reps: validated.reps,
            sets: validated.sets,
            rir: validated.rir,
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
    final plannedVolume = initial.plannedVolume;
    final currentVolume = _currentVolume();
    final liveGap = (plannedVolume != null && currentVolume != null)
        ? currentVolume - plannedVolume
        : null;

    final plannedWeight = initial.isPlanned
        ? initial.weight
        : initial.plannedWeight;
    final plannedReps = initial.isPlanned ? initial.reps : initial.plannedReps;
    final plannedSets = initial.isPlanned ? initial.sets : initial.plannedSets;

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
                        _isCompletingPlan ? '実績を入力' : '筋トレを編集',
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
                      if (plannedWeight != null &&
                          plannedReps != null &&
                          plannedSets != null &&
                          plannedVolume != null) ...[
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
                                  '予定: ${formatWorkoutNumber(plannedWeight)}kg × '
                                  '$plannedReps回 × $plannedSetsセット'
                                  '（${formatWorkoutNumber(plannedVolume)} kg）',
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
                              _weightController.text = formatWorkoutNumber(
                                _previousWorkout!.weight,
                              );
                              _repsController.text =
                                  _previousWorkout!.reps.toString();
                              _setsController.text =
                                  _previousWorkout!.sets.toString();
                              _rirController.text =
                                  _previousWorkout!.rir.toString();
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
                              _SheetNumberStepperRow(
                                label: '重量',
                                helperText: '2.5kg刻み',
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
                          ),
                        ),
                      ),

                      if (currentVolume != null) ...[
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
                                      _isCompletingPlan
                                          ? '今回の実績ボリューム'
                                          : 'ボリューム',
                                      style: textTheme.titleSmall,
                                    ),
                                    const Spacer(),
                                    Text(
                                      '${formatWorkoutNumber(currentVolume)} kg',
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
                                        '${formatSignedWorkoutNumber(liveGap)} kg',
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
  final TextEditingController weightController;
  final TextEditingController repsController;
  final TextEditingController setsController;
  final TextEditingController rirController;

  _DraftExercise({
    required this.exerciseName,
    required this.previousWorkout,
    required double weight,
    required int reps,
    required int sets,
    required int rir,
  }) : weightController = TextEditingController(
         text: formatWorkoutNumber(weight),
       ),
       repsController = TextEditingController(text: reps.toString()),
       setsController = TextEditingController(text: sets.toString()),
       rirController = TextEditingController(text: rir.toString());

  void applyPrevious(Workout source) {
    weightController.text = formatWorkoutNumber(source.weight);
    repsController.text = source.reps.toString();
    setsController.text = source.sets.toString();
    rirController.text = source.rir.toString();
  }

  double? currentVolume() {
    final weight = double.tryParse(weightController.text.trim());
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
    return weight * reps * sets;
  }

  void dispose() {
    weightController.dispose();
    repsController.dispose();
    setsController.dispose();
    rirController.dispose();
  }
}

class _ValidatedExercise {
  final String exerciseName;
  final double weight;
  final int reps;
  final int sets;
  final int rir;

  const _ValidatedExercise({
    required this.exerciseName,
    required this.weight,
    required this.reps,
    required this.sets,
    required this.rir,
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
              '前回: ${formatWorkoutNumber(previous.weight)}kg × '
              '${previous.reps}回 × ${previous.sets}セット',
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

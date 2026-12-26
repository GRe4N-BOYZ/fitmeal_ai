import 'package:flutter/material.dart';

import '../../models/workout.dart';
import '../../models/workout_menu.dart';
import '../../models/workout_menu_exercise.dart';
import '../../models/workout_preset.dart';

class CreateWorkoutMenuScreen extends StatefulWidget {
  const CreateWorkoutMenuScreen({super.key});

  @override
  State<CreateWorkoutMenuScreen> createState() {
    return _CreateWorkoutMenuScreenState();
  }
}

class _CreateWorkoutMenuScreenState extends State<CreateWorkoutMenuScreen> {
  final TextEditingController nameController = TextEditingController();

  // These controllers are kept alive for the lifetime of this screen. A dialog
  // route can still be removing its TextFields when showDialog completes, so
  // disposing them immediately after Navigator.pop can break that teardown.
  final TextEditingController exerciseNameController = TextEditingController();
  final TextEditingController weightController = TextEditingController();
  final TextEditingController repsController = TextEditingController();
  final TextEditingController setsController = TextEditingController();
  final TextEditingController rirController = TextEditingController();
  final TextEditingController durationController = TextEditingController();
  final TextEditingController distanceController = TextEditingController();

  final List<WorkoutMenuExercise> exercises = [];

  @override
  void dispose() {
    nameController.dispose();
    exerciseNameController.dispose();
    weightController.dispose();
    repsController.dispose();
    setsController.dispose();
    rirController.dispose();
    durationController.dispose();
    distanceController.dispose();

    super.dispose();
  }

  Future<void> _addExercise() async {
    exerciseNameController.clear();
    weightController.clear();
    repsController.clear();
    setsController.clear();
    rirController.clear();
    durationController.text = defaultCardioDurationMinutes.toString();
    distanceController.clear();

    final WorkoutMenuExercise? exercise = await showDialog<WorkoutMenuExercise>(
      context: context,

      builder: (dialogContext) {
        String? nameError;
        String? weightError;
        String? repsError;
        String? setsError;
        String? rirError;
        String? durationError;
        String? distanceError;
        bool isBodyweight = false;
        bool isCardio = false;

        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text("種目を追加"),

              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,

                  children: [
                    TextField(
                      controller: exerciseNameController,
                      onChanged: (value) {
                        final inferredCardio = inferIsCardioExercise(value);
                        final inferredBodyweight = inferredCardio
                            ? false
                            : inferIsBodyweightExercise(value);
                        if (inferredCardio != isCardio ||
                            inferredBodyweight != isBodyweight) {
                          setDialogState(() {
                            isCardio = inferredCardio;
                            isBodyweight = inferredBodyweight;
                          });
                        }
                      },
                      decoration: InputDecoration(
                        labelText: "種目名",
                        hintText: "例：ベンチプレス / ランニング",
                        errorText: nameError,
                      ),
                    ),

                    CheckboxListTile(
                      value: isCardio,
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text("有酸素運動（時間・距離で記録）"),
                      onChanged: (value) {
                        setDialogState(() {
                          isCardio = value ?? false;
                          if (isCardio) {
                            isBodyweight = false;
                          }
                          weightError = null;
                          durationError = null;
                          distanceError = null;
                        });
                      },
                    ),

                    if (isCardio) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: durationController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: "時間",
                          suffixText: "分",
                          errorText: durationError,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: distanceController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: "距離（任意）",
                          hintText: "空欄でもOK",
                          suffixText: "km",
                          errorText: distanceError,
                        ),
                      ),
                    ] else ...[
                      CheckboxListTile(
                        value: isBodyweight,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text("自重種目（重量入力を任意にする）"),
                        onChanged: (value) {
                          setDialogState(() {
                            isBodyweight = value ?? false;
                            weightError = null;
                          });
                        },
                      ),

                      const SizedBox(height: 8),

                      TextField(
                        controller: weightController,

                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),

                        decoration: InputDecoration(
                          labelText: isBodyweight ? "追加重量（任意）" : "重量",
                          hintText: isBodyweight ? "空欄または0で自重のみ" : null,
                          suffixText: "kg",
                          errorText: weightError,
                        ),
                      ),

                      const SizedBox(height: 12),

                      TextField(
                        controller: repsController,

                        keyboardType: TextInputType.number,

                        decoration: InputDecoration(
                          labelText: "回数",
                          suffixText: "回",
                          errorText: repsError,
                        ),
                      ),

                      const SizedBox(height: 12),

                      TextField(
                        controller: setsController,

                        keyboardType: TextInputType.number,

                        decoration: InputDecoration(
                          labelText: "セット数",
                          suffixText: "セット",
                          errorText: setsError,
                        ),
                      ),

                      const SizedBox(height: 12),

                      TextField(
                        controller: rirController,

                        keyboardType: TextInputType.number,

                        decoration: InputDecoration(
                          labelText: "RIR",
                          hintText: "例：2",
                          errorText: rirError,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                  },

                  child: const Text("キャンセル"),
                ),

                FilledButton(
                  onPressed: () {
                    final name = exerciseNameController.text.trim();

                    if (isCardio) {
                      final duration = int.tryParse(
                        durationController.text.trim(),
                      );
                      final rawDistance = distanceController.text.trim();
                      final distance = rawDistance.isEmpty
                          ? null
                          : double.tryParse(rawDistance);
                      final isInvalidDistance =
                          rawDistance.isNotEmpty &&
                          (distance == null || distance < 0);

                      setDialogState(() {
                        nameError = name.isEmpty ? "種目名を入力してください" : null;
                        durationError = duration == null || duration <= 0
                            ? "1分以上を入力してください"
                            : null;
                        distanceError = isInvalidDistance
                            ? "0以上の距離を入力してください"
                            : null;
                      });

                      if (name.isEmpty ||
                          duration == null ||
                          duration <= 0 ||
                          isInvalidDistance) {
                        return;
                      }

                      final exercise = WorkoutMenuExercise(
                        exerciseName: name,
                        isCardio: true,
                        durationMinutes: duration,
                        distanceKm: (distance != null && distance > 0)
                            ? distance
                            : null,
                      );
                      Navigator.pop(dialogContext, exercise);
                      return;
                    }

                    final rawWeight = weightController.text.trim();
                    final weight = (isBodyweight && rawWeight.isEmpty)
                        ? 0.0
                        : double.tryParse(rawWeight);

                    final reps = int.tryParse(repsController.text);

                    final sets = int.tryParse(setsController.text);

                    final rir = int.tryParse(rirController.text);

                    final isInvalidWeight = isBodyweight
                        ? (weight == null || weight < 0)
                        : (weight == null || weight <= 0);

                    setDialogState(() {
                      nameError = name.isEmpty ? "種目名を入力してください" : null;

                      weightError = isInvalidWeight
                          ? (isBodyweight
                                ? "0以上の追加重量を入力してください"
                                : "正しい重量を入力してください")
                          : null;

                      repsError = reps == null || reps <= 0
                          ? "1回以上を入力してください"
                          : null;

                      setsError = sets == null || sets <= 0
                          ? "1セット以上を入力してください"
                          : null;

                      rirError = rir == null || rir < 0
                          ? "0以上のRIRを入力してください"
                          : null;
                    });

                    if (name.isEmpty ||
                        isInvalidWeight ||
                        reps == null ||
                        reps <= 0 ||
                        sets == null ||
                        sets <= 0 ||
                        rir == null ||
                        rir < 0) {
                      return;
                    }

                    final exercise = WorkoutMenuExercise(
                      exerciseName: name,
                      weight: weight,
                      reps: reps,
                      sets: sets,
                      rir: rir,
                      isBodyweight: isBodyweight,
                    );

                    Navigator.pop(dialogContext, exercise);
                  },

                  child: const Text("追加"),
                ),
              ],
            );
          },
        );
      },
    );

    if (!mounted || exercise == null) {
      return;
    }

    setState(() {
      exercises.add(exercise);
    });
  }

  void _removeExercise(int index) {
    setState(() {
      exercises.removeAt(index);
    });
  }

  void _reorderExercise(int oldIndex, int newIndex) {
    setState(() {
      final exercise = exercises.removeAt(oldIndex);

      exercises.insert(newIndex, exercise);
    });
  }

  void _saveMenu() {
    final String name = nameController.text.trim();

    if (name.isEmpty || exercises.isEmpty) {
      return;
    }

    final WorkoutMenu menu = WorkoutMenu(
      name: name,
      exercises: List<WorkoutMenuExercise>.from(exercises),
    );

    Navigator.pop(context, menu);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text("メニューを作成")),

      body: Padding(
        padding: const EdgeInsets.all(16),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            Text(
              "メニュー名",
              style: textTheme.titleMedium,
            ),

            const SizedBox(height: 8),

            TextField(
              controller: nameController,

              decoration: const InputDecoration(
                hintText: "例：胸・肩",
              ),
            ),

            const SizedBox(height: 24),

            Text(
              "種目",
              style: textTheme.titleMedium,
            ),

            const SizedBox(height: 4),

            Text(
              "長押しして並び替え・左にスワイプして削除",
              style: textTheme.bodySmall,
            ),

            const SizedBox(height: 8),

            Expanded(
              child: exercises.isEmpty
                  ? Center(
                      child: Text(
                        "まだ種目がありません",
                        style: textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ReorderableListView.builder(
                      itemCount: exercises.length,

                      onReorderItem: _reorderExercise,

                      itemBuilder: (context, index) {
                        final exercise = exercises[index];

                        return Dismissible(
                          key: ValueKey("${exercise.exerciseName}-$index"),

                          direction: DismissDirection.endToStart,

                          background: Container(
                            margin: const EdgeInsets.only(bottom: 8),

                            alignment: Alignment.centerRight,

                            padding: const EdgeInsets.symmetric(horizontal: 20),

                            child: Icon(
                              Icons.delete,
                              color: colorScheme.error,
                            ),
                          ),

                          onDismissed: (direction) {
                            _removeExercise(index);
                          },

                          child: Card(
                            child: ListTile(
                              leading: Icon(
                                exercise.isCardio
                                    ? Icons.directions_run_rounded
                                    : Icons.fitness_center,
                                color: colorScheme.primary,
                              ),

                              title: Text(exercise.exerciseName),

                              subtitle: Text(
                                exercise.isCardio
                                    ? formatWorkoutSpec(
                                        weight: exercise.weight,
                                        reps: exercise.reps,
                                        sets: exercise.sets,
                                        isCardio: true,
                                        durationMinutes:
                                            exercise.durationMinutes,
                                        distanceKm: exercise.distanceKm,
                                      )
                                    : "${formatWorkoutSpec(weight: exercise.weight, reps: exercise.reps, sets: exercise.sets, isBodyweight: exercise.isBodyweight)} / "
                                          "RIR ${exercise.rir}",
                              ),

                              trailing: const Icon(Icons.drag_handle),
                            ),
                          ),
                        );
                      },
                    ),
            ),

            const SizedBox(height: 16),

            SizedBox(
              width: double.infinity,

              child: OutlinedButton.icon(
                onPressed: _addExercise,

                icon: const Icon(Icons.add),

                label: const Text("種目を追加"),
              ),
            ),

            const SizedBox(height: 8),

            SizedBox(
              width: double.infinity,

              child: FilledButton(
                onPressed: _saveMenu,

                child: const Text("保存"),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import 'workout_menu_screen.dart';
import '../../models/workout.dart';
import 'add_workout_screen.dart';
import '../../services/workout_storage.dart';
import '../../models/workout_menu_exercise.dart';

class WorkoutScreen extends StatefulWidget {
  final List<WorkoutMenuExercise>? selectedExercises;

  const WorkoutScreen({super.key, this.selectedExercises});

  @override
  State<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends State<WorkoutScreen> {
  late final List<WorkoutMenuExercise> selectedExercises;
  final List<Workout> workouts = [];

  final WorkoutStorage workoutStorage =
      WorkoutStorage();

  @override
  void initState() {
    super.initState();

    selectedExercises = widget.selectedExercises ?? [];

    _loadWorkouts();
  }
  

  Future<void> _loadWorkouts() async {
    final savedWorkouts =
        await workoutStorage.loadWorkouts();

    if (!mounted) {
      return;
    }

    setState(() {
      workouts.addAll(savedWorkouts);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text("今日のトレーニング"),

        actions: [
          IconButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const WorkoutMenuScreen(),
                ),
              );
            },

            icon: const Icon(Icons.menu),

            tooltip: "トレーニングメニュー",
          ),
        ],
      ),

      body: Padding(
        padding: const EdgeInsets.all(16),

        child: Column(
          children: [
            if (selectedExercises.isNotEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),

                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,

                    children: [
                      Text(
                        "今日のメニュー",
                        style: textTheme.titleLarge,
                      ),

                      const SizedBox(height: 8),

                      for (final exercise in selectedExercises)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),

                          child: Text(
                            "・${exercise.exerciseName}\n"
                            "  ${exercise.weight} kg × "
                            "${exercise.reps}回 × "
                            "${exercise.sets}セット / "
                            "RIR ${exercise.rir}",
                          ),
                        ),
                    ],
                  ),
                ),
              ),

            const SizedBox(height: 16),

            Expanded(
              child: workouts.isEmpty
                  ? Center(
                      child: Text(
                        "まだトレーニングがありません",
                        style: textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: workouts.length,

                      itemBuilder: (context, index) {
                        final workout = workouts[index];

                        return _buildWorkoutCard(workout, index);
                      },
                    ),
            ),

            const SizedBox(height: 16),

            SizedBox(
              width: double.infinity,

              child: FilledButton.icon(
                onPressed: _addWorkout,

                icon: const Icon(Icons.add),

                label: const Text("トレーニングを追加"),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWorkoutCard(Workout workout, int index) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final previousWorkout = _findPreviousWorkout(workout, index);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),

      child: Padding(
        padding: const EdgeInsets.all(16),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            Row(
              children: [
                Icon(
                  Icons.fitness_center,
                  color: colorScheme.primary,
                ),

                const SizedBox(width: 8),

                Text(
                  workout.exerciseName,
                  style: textTheme.titleLarge,
                ),
              ],
            ),

            const SizedBox(height: 16),

            if (previousWorkout != null) ...[
              Text(
                "前回の記録",
                style: textTheme.titleSmall,
              ),

              const SizedBox(height: 4),

              Text(
                "${previousWorkout.weight} kg × "
                "${previousWorkout.reps}回 × "
                "${previousWorkout.sets}セット",
              ),

              Text("RIR ${previousWorkout.rir}"),

              const Divider(height: 24),
            ],

            Text("今回", style: textTheme.titleSmall),

            const SizedBox(height: 4),

            Text(
              "${workout.weight} kg × "
              "${workout.reps}回 × "
              "${workout.sets}セット",
            ),

            Text("RIR ${workout.rir}"),

            if (previousWorkout != null)
              _buildProgressMessage(previousWorkout, workout),
          ],
        ),
      ),
    );
  }

  Widget _buildProgressMessage(Workout previous, Workout current) {
    final theme = Theme.of(context);
    final progressStyle = theme.textTheme.titleSmall?.copyWith(
      color: theme.colorScheme.primary,
    );

    if (current.weight > previous.weight) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),

        child: Text(
          "🔥 前回より重量UP！",
          style: progressStyle,
        ),
      );
    }

    if (current.reps > previous.reps) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),

        child: Text(
          "📈 前回より回数UP！",
          style: progressStyle,
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Workout? _findPreviousWorkout(Workout current, int currentIndex) {
    for (int i = currentIndex - 1; i >= 0; i--) {
      final workout = workouts[i];

      if (workout.exerciseName == current.exerciseName) {
        return workout;
      }
    }

    return null;
  }

  Future<void> _addWorkout() async {
    final Workout? workout = await Navigator.push<Workout>(
      context,

      MaterialPageRoute(builder: (context) => const AddWorkoutScreen()),
    );

    if (workout == null) {
      return;
    }

    setState(() {
      workouts.add(workout);
    });

    await workoutStorage.saveWorkouts(workouts);
  }
}

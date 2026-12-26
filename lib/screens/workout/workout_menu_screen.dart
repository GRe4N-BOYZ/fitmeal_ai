import 'package:flutter/material.dart';

import '../../models/workout.dart';
import '../../models/workout_menu.dart';
import '../../services/workout_menu_storage.dart';
import 'create_workout_menu_screen.dart';
import 'workout_screen.dart';

class WorkoutMenuScreen extends StatefulWidget {
  /// true の場合、メニュー選択時に Navigator.pop で選択メニューを返す。
  /// false（単独表示）の場合は WorkoutScreen へ遷移して展開する。
  final bool selectMode;

  const WorkoutMenuScreen({
    super.key,
    this.selectMode = false,
  });

  @override
  State<WorkoutMenuScreen> createState() {
    return _WorkoutMenuScreenState();
  }
}

class _WorkoutMenuScreenState extends State<WorkoutMenuScreen> {
  final List<WorkoutMenu> menus = [];

  final WorkoutMenuStorage menuStorage = WorkoutMenuStorage();

  @override
  void initState() {
    super.initState();
    _loadMenus();
  }

  Future<void> _loadMenus() async {
    final savedMenus = await menuStorage.loadMenus();

    if (!mounted) {
      return;
    }

    setState(() {
      menus.addAll(savedMenus);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text("トレーニングメニュー")),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Expanded(
              child: menus.isEmpty
                  ? Center(
                      child: Text(
                        "まだメニューがありません",
                        style: textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: menus.length,
                      itemBuilder: (context, index) {
                        final menu = menus[index];
                        return _buildMenuCard(menu);
                      },
                    ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _createMenu,
                icon: const Icon(Icons.add),
                label: const Text("メニューを作成"),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMenuCard(WorkoutMenu menu) {
    final textTheme = Theme.of(context).textTheme;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              menu.name,
              style: textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            for (final exercise in menu.exercises)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  exercise.isCardio
                      ? "・${exercise.exerciseName}\n"
                            "  ${formatWorkoutSpec(weight: exercise.weight, reps: exercise.reps, sets: exercise.sets, isCardio: true, durationMinutes: exercise.durationMinutes, distanceKm: exercise.distanceKm)}"
                      : "・${exercise.exerciseName}\n"
                            "  ${formatWorkoutSpec(weight: exercise.weight, reps: exercise.reps, sets: exercise.sets, isBodyweight: exercise.isBodyweight)} / "
                            "RIR ${exercise.rir}",
                ),
              ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  if (widget.selectMode) {
                    Navigator.pop(context, menu);
                    return;
                  }
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => WorkoutScreen(
                        selectedExercises: menu.exercises,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.play_arrow),
                label: const Text("このメニューで開始"),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createMenu() async {
    final WorkoutMenu? menu = await Navigator.push<WorkoutMenu>(
      context,
      MaterialPageRoute(
        builder: (context) => const CreateWorkoutMenuScreen(),
      ),
    );

    if (!mounted || menu == null) {
      return;
    }

    setState(() {
      menus.add(menu);
    });

    await menuStorage.saveMenus(menus);
  }
}

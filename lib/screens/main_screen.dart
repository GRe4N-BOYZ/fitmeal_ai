import 'package:flutter/material.dart';

import '../services/chain_preset_database.dart';
import '../services/food_database.dart';
import '../services/health_service.dart';
import '../services/home_dish_preset_database.dart';
import '../services/unit_preset_database.dart';
import 'graph/graph_screen.dart';
import 'home/home_screen.dart';
import 'meal/meal_screen.dart';
import 'settings/settings_screen.dart';
import 'workout/workout_screen.dart';

class MainScreen extends StatefulWidget {
  // テストから基準日時・DB・ヘルスサービスを差し込めるようにする任意パラメータ
  final DateTime? initialDate;
  final FoodDatabase? foodDatabase;
  final UnitPresetDatabase? unitPresetDatabase;
  final ChainPresetDatabase? chainPresetDatabase;
  final HomeDishPresetDatabase? homeDishPresetDatabase;
  final HealthService? healthService;

  const MainScreen({
    super.key,
    this.initialDate,
    this.foodDatabase,
    this.unitPresetDatabase,
    this.chainPresetDatabase,
    this.homeDishPresetDatabase,
    this.healthService,
  });

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int currentIndex = 0;

  // 食事タブでレベルアップしたあとにホームタブへ戻った際、
  // レベルアップ演出を発火させるため直前に表示していたレベルを記憶する。
  int? _lastKnownPetLevel;

  Widget _buildCurrentScreen() {
    switch (currentIndex) {
      case 0:
        return HomeScreen(
          initialDate: widget.initialDate,
          healthService: widget.healthService,
          previousLevel: _lastKnownPetLevel,
          onPetLevelLoaded: (level) {
            _lastKnownPetLevel = level;
          },
        );
      case 1:
        return MealScreen(
          initialDate: widget.initialDate,
          foodDatabase: widget.foodDatabase,
          unitPresetDatabase: widget.unitPresetDatabase,
          chainPresetDatabase: widget.chainPresetDatabase,
          homeDishPresetDatabase: widget.homeDishPresetDatabase,
        );
      case 2:
        return WorkoutScreen(initialDate: widget.initialDate);
      case 3:
        return GraphScreen(
          initialDate: widget.initialDate,
          healthService: widget.healthService,
        );
      case 4:
        return const SettingsScreen();
      default:
        return HomeScreen(initialDate: widget.initialDate);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _buildCurrentScreen(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: currentIndex,
        onDestinationSelected: (index) {
          setState(() {
            currentIndex = index;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: "ホーム",
          ),
          NavigationDestination(
            icon: Icon(Icons.restaurant_outlined),
            selectedIcon: Icon(Icons.restaurant),
            label: "食事",
          ),
          NavigationDestination(
            icon: Icon(Icons.fitness_center_outlined),
            selectedIcon: Icon(Icons.fitness_center),
            label: "筋トレ",
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart),
            label: "グラフ",
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: "設定",
          ),
        ],
      ),
    );
  }
}

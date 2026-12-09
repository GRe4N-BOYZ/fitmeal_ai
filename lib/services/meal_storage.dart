import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/meal.dart';

/// 食事記録の保存。WorkoutStorage と同じ方式（SharedPreferences + JSON）。
class MealStorage {
  static const String _key = 'meals';

  Future<void> saveMeals(List<Meal> meals) async {
    final prefs = await SharedPreferences.getInstance();

    final List<String> mealList =
        meals.map((meal) => jsonEncode(meal.toMap())).toList();

    await prefs.setStringList(
      _key,
      mealList,
    );
  }

  Future<List<Meal>> loadMeals() async {
    final prefs = await SharedPreferences.getInstance();

    final List<String>? mealList = prefs.getStringList(_key);

    if (mealList == null) {
      return [];
    }

    return mealList
        .map(
          (meal) => Meal.fromMap(
            jsonDecode(meal) as Map<String, dynamic>,
          ),
        )
        .toList();
  }

  Future<void> clearMeals() async {
    final prefs = await SharedPreferences.getInstance();

    await prefs.remove(_key);
  }
}

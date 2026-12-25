import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/custom_food.dart';

/// カスタム食品の保存。MealStorage / WorkoutStorage と同じ方式（SharedPreferences + JSON）。
class CustomFoodStorage {
  static const String _key = 'custom_foods';

  Future<void> saveCustomFoods(List<CustomFood> foods) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = foods.map((f) => jsonEncode(f.toMap())).toList();
    await prefs.setStringList(_key, encoded);
  }

  Future<List<CustomFood>> loadCustomFoods() async {
    final prefs = await SharedPreferences.getInstance();
    final rawList = prefs.getStringList(_key);
    if (rawList == null) {
      return [];
    }

    return rawList
        .map(
          (item) => CustomFood.fromMap(
            jsonDecode(item) as Map<String, dynamic>,
          ),
        )
        .toList();
  }

  /// カスタム食品を登録・更新する。
  /// 同じ ID、または同じバーコード（空でない場合）の既存データがあれば差し替える。
  Future<List<CustomFood>> upsertCustomFood(CustomFood food) async {
    final current = await loadCustomFoods();
    final targetBarcode = food.barcode != null
        ? normalizeBarcode(food.barcode!)
        : null;

    final updated = <CustomFood>[food];
    for (final existing in current) {
      final sameId = existing.id == food.id;
      final sameBarcode =
          targetBarcode != null &&
          targetBarcode.isNotEmpty &&
          existing.barcode != null &&
          normalizeBarcode(existing.barcode!) == targetBarcode;
      if (!sameId && !sameBarcode) {
        updated.add(existing);
      }
    }

    await saveCustomFoods(updated);
    return updated;
  }

  Future<List<CustomFood>> deleteCustomFood(String id) async {
    final current = await loadCustomFoods();
    final updated = current.where((f) => f.id != id).toList();
    await saveCustomFoods(updated);
    return updated;
  }

  Future<CustomFood?> findByBarcode(String barcode) async {
    final current = await loadCustomFoods();
    return findCustomFoodByBarcode(current, barcode);
  }

  Future<void> clearCustomFoods() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}

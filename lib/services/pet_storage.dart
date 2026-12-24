import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/pet.dart';

/// 育成状態の保存。MealStorage と同じ方式（SharedPreferences + JSON）。
class PetStorage {
  static const String _key = 'pet_state';

  Future<void> savePetState(PetState state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(state.toMap()));
  }

  Future<PetState> loadPetState() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);

    if (raw == null) {
      return const PetState();
    }

    return PetState.fromMap(jsonDecode(raw) as Map<String, dynamic>);
  }

  Future<void> clearPetState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}

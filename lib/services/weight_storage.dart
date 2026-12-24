import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/weight_record.dart';

/// 体重履歴の保存。MealStorage / WorkoutStorage と同じ方式（SharedPreferences + JSON）。
class WeightStorage {
  static const String _key = 'weight_records';

  Future<void> saveRecords(List<WeightRecord> records) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = records.map((record) => jsonEncode(record.toMap())).toList();
    await prefs.setStringList(_key, encoded);
  }

  Future<List<WeightRecord>> loadRecords() async {
    final prefs = await SharedPreferences.getInstance();
    final rawList = prefs.getStringList(_key);
    if (rawList == null) {
      return [];
    }

    return rawList
        .map(
          (item) => WeightRecord.fromMap(
            jsonDecode(item) as Map<String, dynamic>,
          ),
        )
        .toList();
  }

  /// 新しい体重記録を1件追加して保存し、更新後の履歴一覧を返す。
  Future<List<WeightRecord>> addRecord(WeightRecord record) async {
    final records = await loadRecords();
    records.add(record);
    await saveRecords(records);
    return records;
  }

  Future<void> clearRecords() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}

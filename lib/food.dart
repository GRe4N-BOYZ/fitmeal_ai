// FitMeal 組み込み検証用モデル: foods.json の読み込み・検索・量計算
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// 食品（成分表の1行）。栄養素はいずれも可食部100gあたり。
class Food {
  final String id;
  final String group;
  final String name;
  final double? kcal;
  final double? protein;
  final double? fat;
  final double? carbs;
  final double? fiber;
  final double? salt;
  final double? potassium;
  final double? calcium;
  final double? iron;
  final double? vitaminC;

  const Food({
    required this.id,
    required this.group,
    required this.name,
    this.kcal,
    this.protein,
    this.fat,
    this.carbs,
    this.fiber,
    this.salt,
    this.potassium,
    this.calcium,
    this.iron,
    this.vitaminC,
  });

  factory Food.fromJson(Map<String, dynamic> j) => Food(
        id: j['food_id'] as String,
        group: (j['group'] ?? '') as String,
        name: j['name'] as String,
        kcal: (j['energy_kcal'] as num?)?.toDouble(),
        protein: (j['protein_g'] as num?)?.toDouble(),
        fat: (j['fat_g'] as num?)?.toDouble(),
        carbs: (j['carbs_g'] as num?)?.toDouble(),
        fiber: (j['fiber_g'] as num?)?.toDouble(),
        salt: (j['salt_g'] as num?)?.toDouble(),
        potassium: (j['potassium_mg'] as num?)?.toDouble(),
        calcium: (j['calcium_mg'] as num?)?.toDouble(),
        iron: (j['iron_mg'] as num?)?.toDouble(),
        vitaminC: (j['vitamin_c_mg'] as num?)?.toDouble(),
      );

  /// 指定グラムに換算した栄養素を返す
  Nutrition scale(double grams) => Nutrition(
        kcal: _s(kcal, grams),
        protein: _s(protein, grams),
        fat: _s(fat, grams),
        carbs: _s(carbs, grams),
        fiber: _s(fiber, grams),
        salt: _s(salt, grams),
      );

  static double? _s(double? per100, double grams) =>
      per100 == null ? null : per100 * grams / 100;
}

/// 換算後の栄養素
class Nutrition {
  final double? kcal;
  final double? protein;
  final double? fat;
  final double? carbs;
  final double? fiber;
  final double? salt;

  const Nutrition({
    this.kcal,
    this.protein,
    this.fat,
    this.carbs,
    this.fiber,
    this.salt,
  });
}

/// 食品データベース。アプリ起動時にアセットから読み込む。
class FoodDb {
  final List<Food> foods;
  const FoodDb(this.foods);

  static Future<FoodDb> load() async {
    final raw = await rootBundle.loadString('assets/foods.json');
    return FoodDb.parse(raw);
  }

  /// テストからも使えるよう、JSON文字列のパースを分離
  factory FoodDb.parse(String raw) {
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final list = (decoded['foods'] as List)
        .map((e) => Food.fromJson(e as Map<String, dynamic>))
        .toList();
    return FoodDb(list);
  }

  /// 一般名→成分表の表記ゆれ吸収（最小限の同義語辞書）
  static const aliases = {
    '鶏むね肉': 'にわとり むね',
    '鶏もも肉': 'にわとり もも',
    'ごはん': 'めし',
    '白米': 'めし',
  };

  /// 名前検索。［主品目］を優先して返す。
  List<Food> search(String query) {
    final q = aliases[query] ?? query;
    final terms = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
    final hits = foods.where((f) {
      final n = f.name.replaceAll(' ', '');
      return terms.every((t) => n.contains(t.replaceAll(' ', '')));
    }).toList();
    hits.sort((a, b) {
      final am = a.name.contains('主品目') ? 0 : 1;
      final bm = b.name.contains('主品目') ? 0 : 1;
      return am.compareTo(bm);
    });
    return hits;
  }
}

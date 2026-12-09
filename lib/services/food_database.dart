import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../models/food.dart';

/// 食品成分表データベース。
/// 出典: 日本食品標準成分表（八訂）増補2023年（文部科学省）から引用
class FoodDatabase {
  final List<Food> foods;

  const FoodDatabase(this.foods);

  static Future<FoodDatabase> load() async {
    final raw = await rootBundle.loadString('assets/foods.json');
    return FoodDatabase.parse(raw);
  }

  /// テストからも使えるよう、JSON文字列のパースを分離
  factory FoodDatabase.parse(String raw) {
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final list = (decoded['foods'] as List)
        .map((e) => Food.fromJson(e as Map<String, dynamic>))
        .toList();
    return FoodDatabase(list);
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

  Food? byId(String id) {
    for (final f in foods) {
      if (f.id == id) return f;
    }
    return null;
  }
}

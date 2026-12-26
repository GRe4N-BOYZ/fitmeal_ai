import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../models/food.dart';
import 'search_normalizer.dart';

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

  /// 一般名→成分表の表記ゆれ吸収（後方互換参照用。検索本体は [search_normalizer.dart] を使用）
  static const aliases = {
    '鶏むね肉': 'にわとり むね',
    '鶏もも肉': 'にわとり もも',
    'ごはん': 'めし',
    '白米': 'めし',
  };

  /// 名前検索。表記ゆれ（かな/カナ・長音・小書き・同義語）に対応し、
  /// 完全一致・前方一致および［主品目］を上位に返す。
  List<Food> search(String query) {
    return rankSearchItems<Food>(
      items: foods,
      query: query,
      primaryTextOf: (food) => food.name,
      domain: SearchDomain.food,
      tieBreaker: (a, b) {
        final am = a.name.contains('主品目') ? 0 : 1;
        final bm = b.name.contains('主品目') ? 0 : 1;
        return am.compareTo(bm);
      },
    );
  }

  Food? byId(String id) {
    for (final f in foods) {
      if (f.id == id) return f;
    }
    return null;
  }
}

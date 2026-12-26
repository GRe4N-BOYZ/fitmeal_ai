import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../models/home_dish_preset.dart';
import 'search_normalizer.dart';

/// 家庭料理プリセットのデータベース（assets/home_dish_presets.json）。
///
/// 全品が家庭料理の代表的な推定値であり、UI上で「推定」表示とあわせて提示する。
class HomeDishPresetDatabase {
  final List<HomeDishPreset> items;

  const HomeDishPresetDatabase(this.items);

  static Future<HomeDishPresetDatabase> load() async {
    final raw = await rootBundle.loadString('assets/home_dish_presets.json');
    return HomeDishPresetDatabase.parse(raw);
  }

  /// テストからも使えるよう、JSON文字列のパースを分離。
  factory HomeDishPresetDatabase.parse(String raw) {
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final list = (decoded['items'] as List? ?? [])
        .map((e) => HomeDishPreset.fromJson(e as Map<String, dynamic>))
        .toList();
    return HomeDishPresetDatabase(list);
  }

  /// 家庭料理のひらがな・カタカナ・漢字の表記ゆれを吸収するための最小限の辞書。
  /// 検索本体は共通正規化・同義語辞書（[search_normalizer.dart]）を利用する。
  static const Map<String, String> dishAliases = {
    'なべ': '鍋',
    'かれー': 'カレー',
    'みそ汁': '味噌汁',
    'みそしる': '味噌汁',
    'とんじる': '豚汁',
    'にくじゃが': '肉じゃが',
    'からあげ': '唐揚げ',
    'から揚げ': '唐揚げ',
    'しょうが焼き': '生姜焼き',
    'しょうがやき': '生姜焼き',
    'おやこどん': '親子丼',
    '炒飯': 'チャーハン',
    'やきそば': '焼きそば',
    'ぎょうざ': '餃子',
    'ギョウザ': '餃子',
    'マーボー豆腐': '麻婆豆腐',
    'まーぼーどうふ': '麻婆豆腐',
    'やさいいため': '野菜炒め',
    'ひややっこ': '冷奴',
    'tkg': '卵かけごはん',
    'たまごかけごはん': '卵かけごはん',
    'めだまやき': '目玉焼き',
    'さば': 'サバ',
    '鯖': 'サバ',
    'しゃけ': '鮭',
    'さけ': '鮭',
    'すきやき': 'すき焼き',
    'らーめん': 'ラーメン',
  };

  /// 料理名で検索する。表記ゆれ吸収・同義語展開・完全一致/前方一致優先に対応。
  List<HomeDishPreset> search(String query) {
    return rankSearchItems<HomeDishPreset>(
      items: items,
      query: query,
      primaryTextOf: (item) => item.name,
      domain: SearchDomain.food,
    );
  }

  /// ID からプリセットを取得する。見つからなければ null。
  HomeDishPreset? byId(String id) {
    for (final item in items) {
      if (item.id == id) {
        return item;
      }
    }
    return null;
  }
}

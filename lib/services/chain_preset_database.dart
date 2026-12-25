import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../models/chain_preset.dart';

/// 外食チェーン既製品プリセットのデータベース（assets/chain_presets.json）。
///
/// 出典方針:
/// - 各チェーンの公式栄養成分表から引用し、各品目の `source` に出典URLを保持する。
/// - 公式がカロリーのみ公表している品目は `estimated: true` とし、PFCが推定値で
///   あることを画面上で明示する。
class ChainPresetDatabase {
  final List<ChainPreset> items;

  const ChainPresetDatabase(this.items);

  static Future<ChainPresetDatabase> load() async {
    final raw = await rootBundle.loadString('assets/chain_presets.json');
    return ChainPresetDatabase.parse(raw);
  }

  /// テストからも使えるよう、JSON文字列のパースを分離。
  factory ChainPresetDatabase.parse(String raw) {
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final list = (decoded['items'] as List? ?? [])
        .map((e) => ChainPreset.fromJson(e as Map<String, dynamic>))
        .toList();
    return ChainPresetDatabase(list);
  }

  /// チェーン名の略称・表記ゆれを正式チェーン名へ展開する辞書。
  /// 例: 「マック」→「マクドナルド」、「ケンタッキー」「KFC」→「ケンタッキーフライドチキン」
  static const Map<String, String> chainAliases = {
    'マック': 'マクドナルド',
    'マクド': 'マクドナルド',
    'mcdonalds': 'マクドナルド',
    'mcdonald': 'マクドナルド',
    'ケンタッキー': 'ケンタッキーフライドチキン',
    'ケンタ': 'ケンタッキーフライドチキン',
    'kfc': 'ケンタッキーフライドチキン',
    'よしのや': '吉野家',
    'yoshinoya': '吉野家',
    'すきや': 'すき家',
    'スキヤ': 'すき家',
    'sukiya': 'すき家',
    'サイゼ': 'サイゼリヤ',
    'サイゼリア': 'サイゼリヤ',
    'saizeriya': 'サイゼリヤ',
  };

  /// 品目名・チェーン名（略称含む）で検索する。スペース区切りのAND検索に対応。
  List<ChainPreset> search(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const [];
    }

    final terms = trimmed
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();

    return items.where((item) {
      final compactName = item.name.replaceAll(' ', '').toLowerCase();
      return terms.every((term) {
        final compactTerm = term.replaceAll(' ', '');
        if (compactName.contains(compactTerm)) {
          return true;
        }
        // 略称（例: マック、KFC、サイゼリア）が正式チェーン名に展開できれば照合する
        final expanded = chainAliases[compactTerm];
        if (expanded != null &&
            compactName.contains(expanded.toLowerCase())) {
          return true;
        }
        return false;
      });
    }).toList();
  }

  /// ID からプリセットを取得する。見つからなければ null。
  ChainPreset? byId(String id) {
    for (final item in items) {
      if (item.id == id) {
        return item;
      }
    }
    return null;
  }

  /// 収録されているチェーン名一覧（JSON の登場順で重複除去）。
  List<String> get chainNames {
    final seen = <String>{};
    final result = <String>[];
    for (final item in items) {
      if (seen.add(item.chainName)) {
        result.add(item.chainName);
      }
    }
    return result;
  }

  /// 指定チェーンに属する品目一覧を返す。
  List<ChainPreset> byChain(String chainName) {
    return items.where((item) => item.chainName == chainName).toList();
  }

  /// 各チェーンから定番の代表品目を1品ずつ抽出して返す（「よく使う食品」初期表示用）。
  List<ChainPreset> get representativeItems {
    final seenChains = <String>{};
    final result = <ChainPreset>[];
    for (final item in items) {
      if (seenChains.add(item.chainName)) {
        result.add(item);
      }
    }
    return result;
  }
}

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../models/food.dart';
import '../models/unit_preset.dart';

/// 単位プリセットと量感係数のデータベース（assets/units.json）。
/// 出典: 日本食品標準成分表（八訂）増補2023年（文部科学省）から引用。単位のgは目安量
class UnitPresetDatabase {
  final List<AmountLevel> amountLevels;
  final List<FoodUnitPreset> presets;
  final Map<String, List<UnitOption>> groupDefaults;

  const UnitPresetDatabase({
    required this.amountLevels,
    required this.presets,
    required this.groupDefaults,
  });

  static Future<UnitPresetDatabase> load() async {
    final raw = await rootBundle.loadString('assets/units.json');
    return UnitPresetDatabase.parse(raw);
  }

  /// テストからも使えるよう、JSON文字列のパースを分離
  factory UnitPresetDatabase.parse(String raw) {
    final decoded = jsonDecode(raw) as Map<String, dynamic>;

    final meta = decoded['meta'] as Map<String, dynamic>? ?? {};
    final rawLevels = meta['amount_levels'] as Map<String, dynamic>? ?? {};
    final amountLevels = rawLevels.entries
        .map(
          (e) => AmountLevel(
            label: e.key,
            factor: (e.value as num).toDouble(),
          ),
        )
        .toList();

    final presets = (decoded['presets'] as List? ?? [])
        .map((e) => FoodUnitPreset.fromJson(e as Map<String, dynamic>))
        .toList();

    final rawGroups =
        decoded['group_defaults'] as Map<String, dynamic>? ?? {};
    final groupDefaults = <String, List<UnitOption>>{};
    for (final entry in rawGroups.entries) {
      groupDefaults[entry.key] = (entry.value as List)
          .map((e) => UnitOption.fromJson(e as Map<String, dynamic>))
          .toList();
    }

    return UnitPresetDatabase(
      amountLevels: amountLevels,
      presets: presets,
      groupDefaults: groupDefaults,
    );
  }

  /// 食品に対応する単位候補を返す。
  /// 1. 食品IDに一致する専用プリセットがあればそれを優先する
  /// 2. なければ食品群（穀類・肉類など）のデフォルト単位にフォールバックする
  /// 3. どちらにも該当しない場合は空リストを返す（画面側でグラム直接入力になる）
  List<UnitOption> optionsFor(Food food) {
    final matchedPresets = presets
        .where((p) => p.foodId == food.id)
        .map((p) => p.option)
        .toList();
    if (matchedPresets.isNotEmpty) {
      return matchedPresets;
    }

    return groupDefaults[food.group] ?? const [];
  }

  /// 「ふつう」（係数1.0）に該当する既定の量感を返す。
  AmountLevel get defaultAmountLevel {
    for (final level in amountLevels) {
      if (level.factor == 1.0) {
        return level;
      }
    }
    return amountLevels.isNotEmpty
        ? amountLevels.first
        : const AmountLevel(label: 'ふつう', factor: 1.0);
  }
}

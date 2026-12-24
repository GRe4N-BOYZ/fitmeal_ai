import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/models/food.dart';
import 'package:fitmeal_ai/services/food_database.dart';
import 'package:fitmeal_ai/services/unit_preset_database.dart';

void main() {
  final foodDb = FoodDatabase.parse(
    File('assets/foods.json').readAsStringSync(),
  );
  final unitDb = UnitPresetDatabase.parse(
    File('assets/units.json').readAsStringSync(),
  );

  test('量感係数（少なめ・ふつう・多め）が読み込める', () {
    expect(unitDb.amountLevels.length, 3);
    expect(unitDb.amountLevels[0].label, '少なめ');
    expect(unitDb.amountLevels[0].factor, 0.7);
    expect(unitDb.amountLevels[1].label, 'ふつう');
    expect(unitDb.amountLevels[1].factor, 1.0);
    expect(unitDb.amountLevels[2].label, '多め');
    expect(unitDb.amountLevels[2].factor, 1.3);
    expect(unitDb.defaultAmountLevel.label, 'ふつう');
  });

  test('全プリセットの food_id が foods.json に存在する', () {
    expect(unitDb.presets, isNotEmpty);
    for (final preset in unitDb.presets) {
      expect(
        foodDb.byId(preset.foodId),
        isNotNull,
        reason: 'food_id ${preset.foodId} (${preset.label}) が見つかりません',
      );
    }
  });

  test('専用プリセットがある食品は食品IDの単位を優先して返す', () {
    // 食パン（穀類だが専用プリセット「1枚 60g」を持つ）
    final bread = foodDb.byId('01026')!;
    final options = unitDb.optionsFor(bread);
    expect(options.length, 1);
    expect(options.first.unit, '1枚');
    expect(options.first.grams, 60);
  });

  test('専用プリセットがない食品は食品群のデフォルト単位にフォールバックする', () {
    // 穀類のオートミール（専用プリセットなし）
    final oatmeal = foodDb.byId('01004')!;
    final options = unitDb.optionsFor(oatmeal);
    expect(options.length, 2);
    expect(options[0].unit, '1杯');
    expect(options[0].grams, 150);
    expect(options[1].unit, '1人前');
    expect(options[1].grams, 200);
  });

  test('対応するプリセットも食品群デフォルトもない場合は空リストを返す', () {
    const unknownGroupFood = Food(
      id: '99999',
      group: '菓子類',
      name: 'テスト菓子',
    );
    expect(unitDb.optionsFor(unknownGroupFood), isEmpty);
  });

  test('単位と量感からグラム数が正しく換算される', () {
    final rice = foodDb.byId('01088')!;
    final bowl = unitDb.optionsFor(rice).first; // 1杯 = 150g

    expect(bowl.applyFactor(0.7), 105.0);
    expect(bowl.applyFactor(1.0), 150.0);
    expect(bowl.applyFactor(1.3), 195.0);
  });
}

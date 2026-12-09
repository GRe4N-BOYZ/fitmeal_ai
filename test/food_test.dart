import 'dart:io';

import 'package:fitmeal_ai/food.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late FoodDb db;

  setUpAll(() {
    db = FoodDb.parse(File('assets/foods.json').readAsStringSync());
  });

  test('全食品が読み込める', () {
    expect(db.foods.length, 2538);
  });

  test('「むね」で鶏むね肉（皮なし・生）がヒットし、主品目が先頭に来る', () {
    final hits = db.search('むね');
    expect(hits, isNotEmpty);
    final skinless = hits.firstWhere((f) => f.id == '11220');
    expect(skinless.name, contains('皮なし'));
    expect(skinless.kcal, 105.0);
    expect(skinless.protein, 23.3);
  });

  test('同義語「鶏むね肉」でも検索できる', () {
    final hits = db.search('鶏むね肉');
    expect(hits.any((f) => f.id == '11220'), isTrue);
  });

  test('150g換算: 鶏むね肉（皮なし・生）は 157.5kcal / P 34.95g', () {
    final f = db.foods.firstWhere((e) => e.id == '11220');
    final n = f.scale(150);
    expect(n.kcal, closeTo(157.5, 0.01));
    expect(n.protein, closeTo(34.95, 0.01));
    expect(n.fat, closeTo(2.85, 0.01));
  });
}

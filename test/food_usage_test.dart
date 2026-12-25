import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/models/meal.dart';
import 'package:fitmeal_ai/services/food_usage.dart';

Meal _meal({
  required String foodName,
  String? foodId,
  required DateTime date,
}) {
  return Meal(
    mealType: MealType.lunch,
    foodName: foodName,
    quantity: 100,
    foodId: foodId,
    date: date,
    caloriesPer100g: 100,
    proteinPer100g: 10,
    fatPer100g: 2,
    carbsPer100g: 10,
  );
}

void main() {
  group('aggregateFoodUsage', () {
    test('空の履歴からは空の集計を返す', () {
      final summary = aggregateFoodUsage(const []);
      expect(summary.isEmpty, isTrue);
      expect(summary.lookup(foodId: '01088', foodName: 'ごはん'), isNull);
    });

    test('foodId ごとに使用回数と最新の最終使用日時を集計する', () {
      final t1 = DateTime(2026, 5, 1, 8, 0);
      final t2 = DateTime(2026, 5, 3, 19, 0);
      final t3 = DateTime(2026, 5, 2, 12, 0);

      final summary = aggregateFoodUsage([
        _meal(foodName: 'ごはん', foodId: '01088', date: t1),
        // 同じ foodId で正式名称が違っても同一食品として合算される
        _meal(foodName: 'こめ ［水稲めし］ 精白米 うるち米', foodId: '01088', date: t2),
        // 時系列が前後して保存されていても最新の t2 が最終使用日時になる
        _meal(foodName: 'ごはん', foodId: '01088', date: t3),
      ]);

      final stat = summary.lookup(foodId: '01088', foodName: 'ごはん');
      expect(stat, isNotNull);
      expect(stat!.count, 3);
      expect(stat.lastUsedAt, t2);
    });

    test('foodId が無い旧データ・手入力は foodName で集計し、foodId あり記録と二重カウントせず合算する', () {
      final t1 = DateTime(2026, 5, 1, 8, 0);
      final t2 = DateTime(2026, 5, 4, 12, 0);
      final t3 = DateTime(2026, 5, 5, 19, 0);

      final summary = aggregateFoodUsage([
        _meal(foodName: 'ごはん', foodId: '01088', date: t1),
        _meal(foodName: 'ごはん', foodId: null, date: t2),
        _meal(foodName: 'キムチ鍋（1人前）', foodId: null, date: t3),
      ]);

      // foodId あり1件 + foodId なし1件 = 2件（二重カウントされない）
      final rice = summary.lookup(foodId: '01088', foodName: 'ごはん');
      expect(rice, isNotNull);
      expect(rice!.count, 2);
      expect(rice.lastUsedAt, t2);

      // foodId 無しのみで記録された食品も名前でヒットする
      final kimchi = summary.lookup(
        foodId: 'home_dish:キムチ鍋（1人前）',
        foodName: 'キムチ鍋（1人前）',
      );
      expect(kimchi, isNotNull);
      expect(kimchi!.count, 1);
      expect(kimchi.lastUsedAt, t3);
    });
  });

  group('sortByFoodUsage', () {
    test('使用回数が多い順→同回数なら最終使用日時が新しい順→未記録は元の順で後ろに並ぶ', () {
      final summary = aggregateFoodUsage([
        // B: 1回（5/10 — 最も新しいが1回のみ）
        _meal(foodName: 'B', foodId: 'id_b', date: DateTime(2026, 5, 10, 12, 0)),
        // C: 2回（最新 5/2）
        _meal(foodName: 'C', foodId: 'id_c', date: DateTime(2026, 5, 1, 12, 0)),
        _meal(foodName: 'C', foodId: 'id_c', date: DateTime(2026, 5, 2, 12, 0)),
        // D: 2回（最新 5/8 — Cと同回数だがより新しい）
        _meal(foodName: 'D', foodId: 'id_d', date: DateTime(2026, 5, 3, 12, 0)),
        _meal(foodName: 'D', foodId: 'id_d', date: DateTime(2026, 5, 8, 12, 0)),
        // E: 3回（最新 5/1 — 最も古い日付だが回数最多）
        _meal(foodName: 'E', foodId: 'id_e', date: DateTime(2026, 5, 1, 7, 0)),
        _meal(foodName: 'E', foodId: 'id_e', date: DateTime(2026, 5, 1, 12, 0)),
        _meal(foodName: 'E', foodId: 'id_e', date: DateTime(2026, 5, 1, 19, 0)),
      ]);

      final items = ['id_a', 'id_b', 'id_c', 'id_d', 'id_e', 'id_f'];
      final sorted = sortByFoodUsage(
        items,
        getUsage: (id) => summary.lookup(foodId: id),
      );

      // E(3回) -> D(2回, 5/8) -> C(2回, 5/2) -> B(1回, 5/10) -> 未記録 A, F は元の相対順
      expect(sorted, ['id_e', 'id_d', 'id_c', 'id_b', 'id_a', 'id_f']);
      // 元のリストを変更しない（純粋関数）
      expect(items, ['id_a', 'id_b', 'id_c', 'id_d', 'id_e', 'id_f']);
    });

    test('履歴が空のときは元の並び順を完全に保つ', () {
      const summary = FoodUsageSummary.empty();
      final items = ['x', 'y', 'z'];
      final sorted = sortByFoodUsage(
        items,
        getUsage: (id) => summary.lookup(foodId: id),
      );
      expect(sorted, ['x', 'y', 'z']);
    });

    test('使用回数と最終使用日時が完全一致する項目同士も元の順序を保つ', () {
      final sameTime = DateTime(2026, 5, 5, 12, 0);
      final summary = aggregateFoodUsage([
        _meal(foodName: 'first', foodId: 'id_1', date: sameTime),
        _meal(foodName: 'second', foodId: 'id_2', date: sameTime),
      ]);

      final sorted = sortByFoodUsage(
        ['id_2', 'id_1'],
        getUsage: (id) => summary.lookup(foodId: id),
      );
      expect(sorted, ['id_2', 'id_1']);
    });
  });
}

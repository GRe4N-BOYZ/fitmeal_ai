import '../models/meal.dart';

/// 食品名を比較用に正規化する（前後空白除去＋小文字化）。
String normalizeFoodUsageName(String? name) {
  if (name == null) {
    return '';
  }
  return name.trim().toLowerCase();
}

/// 食品ごとの使用回数と最終使用日時。
class FoodUsageStat {
  final int count;
  final DateTime lastUsedAt;

  const FoodUsageStat({
    required this.count,
    required this.lastUsedAt,
  });

  /// 2つの統計を合算した新しい統計を返す（使用回数は加算、最終使用日時は新しい方を採用）。
  FoodUsageStat merge(FoodUsageStat other) {
    return FoodUsageStat(
      count: count + other.count,
      lastUsedAt: lastUsedAt.isAfter(other.lastUsedAt)
          ? lastUsedAt
          : other.lastUsedAt,
    );
  }
}

/// 食事記録の履歴から集計した食品別の使用頻度インデックス。
///
/// - `foodId` を持つ記録は `foodId` ごとに集計する（同じ成分表IDでも表示名が
///   「ごはん」と「こめ ［水稲めし］…」に分かれるケースを同一食品として束ねるため）。
/// - `foodId` が無い記録（手入力・旧データ）は正規化した `foodName` ごとに集計し、
///   照合時に合算しても二重カウントにならないよう分離して保持する。
class FoodUsageSummary {
  final Map<String, FoodUsageStat> byFoodId;
  final Map<String, FoodUsageStat> byNameWithoutId;

  const FoodUsageSummary({
    this.byFoodId = const {},
    this.byNameWithoutId = const {},
  });

  const FoodUsageSummary.empty()
      : byFoodId = const {},
        byNameWithoutId = const {};

  bool get isEmpty => byFoodId.isEmpty && byNameWithoutId.isEmpty;

  /// 指定した食品（foodId と表示名・別名）の使用統計を返す。記録が無ければ null。
  FoodUsageStat? lookup({
    String? foodId,
    String? foodName,
    String? fallbackFoodName,
  }) {
    FoodUsageStat? result;

    final normalizedId = foodId?.trim();
    if (normalizedId != null && normalizedId.isNotEmpty) {
      result = byFoodId[normalizedId];
    }

    final checkedNames = <String>{};
    for (final rawName in [foodName, fallbackFoodName]) {
      final key = normalizeFoodUsageName(rawName);
      if (key.isEmpty || !checkedNames.add(key)) {
        continue;
      }
      final nameStat = byNameWithoutId[key];
      if (nameStat != null) {
        result = result == null ? nameStat : result.merge(nameStat);
      }
    }

    return result;
  }
}

/// 食事記録の履歴から食品ごとの使用回数と最終使用日時を集計する純粋関数。
FoodUsageSummary aggregateFoodUsage(List<Meal> meals) {
  if (meals.isEmpty) {
    return const FoodUsageSummary.empty();
  }

  final byFoodId = <String, FoodUsageStat>{};
  final byNameWithoutId = <String, FoodUsageStat>{};

  for (final meal in meals) {
    final normalizedId = meal.foodId?.trim();
    final current = FoodUsageStat(count: 1, lastUsedAt: meal.date);

    if (normalizedId != null && normalizedId.isNotEmpty) {
      final existing = byFoodId[normalizedId];
      byFoodId[normalizedId] =
          existing == null ? current : existing.merge(current);
      continue;
    }

    final normalizedName = normalizeFoodUsageName(meal.foodName);
    if (normalizedName.isEmpty) {
      continue;
    }
    final existing = byNameWithoutId[normalizedName];
    byNameWithoutId[normalizedName] =
        existing == null ? current : existing.merge(current);
  }

  return FoodUsageSummary(
    byFoodId: Map.unmodifiable(byFoodId),
    byNameWithoutId: Map.unmodifiable(byNameWithoutId),
  );
}

/// 使用回数（多い順）→ 最終使用日時（新しい順）で並べ替える純粋関数。
///
/// - 記録のある食品を先頭に置き、記録したことのない食品（`getUsage == null`）は
///   元の相対順を保ったまま後ろに置く。
/// - 使用回数・最終使用日時が同じ項目同士も元の相対順を維持する（安定ソート）。
List<T> sortByFoodUsage<T>(
  List<T> items, {
  required FoodUsageStat? Function(T item) getUsage,
}) {
  if (items.length <= 1) {
    return List<T>.from(items);
  }

  final indexed = items.asMap().entries.toList();
  indexed.sort((a, b) {
    final usageA = getUsage(a.value);
    final usageB = getUsage(b.value);

    if (usageA != null && usageB == null) {
      return -1;
    }
    if (usageA == null && usageB != null) {
      return 1;
    }

    if (usageA != null && usageB != null) {
      // 1. 使用回数が多い順
      final countCompare = usageB.count.compareTo(usageA.count);
      if (countCompare != 0) {
        return countCompare;
      }
      // 2. 同回数なら最終使用日時が新しい順
      final dateCompare = usageB.lastUsedAt.compareTo(usageA.lastUsedAt);
      if (dateCompare != 0) {
        return dateCompare;
      }
    }

    // 3. 同条件・未記録同士は元の並び順をそのまま維持する
    return a.key.compareTo(b.key);
  });

  return indexed.map((entry) => entry.value).toList();
}

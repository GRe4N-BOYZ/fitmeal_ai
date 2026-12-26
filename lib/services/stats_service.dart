import '../models/meal.dart';
import '../models/weight_record.dart';
import '../models/workout.dart';
import '../models/workout_preset.dart';

/// 1日分の栄養素集計結果。
class DailyNutritionStat {
  /// 対象日（時刻を切り捨てた年月日）。
  final DateTime date;

  /// 当日の合計カロリー（kcal）。記録なしの場合は 0。
  final double calories;

  /// 当日の合計タンパク質（g）。記録なしの場合は 0。
  final double protein;

  /// 当日の合計脂質（g）。記録なしの場合は 0。
  final double fat;

  /// 当日の合計炭水化物（g）。記録なしの場合は 0。
  final double carbs;

  const DailyNutritionStat({
    required this.date,
    this.calories = 0,
    this.protein = 0,
    this.fat = 0,
    this.carbs = 0,
  });

  /// PFC合計グラム数（積み上げ棒グラフの高さ計算用）。
  double get totalPfcGrams => protein + fat + carbs;

  /// 当日にいずれかの食事記録があるか。
  bool get hasRecord => calories > 0 || protein > 0 || fat > 0 || carbs > 0;
}

/// 1日分の筋トレ総ボリューム集計結果。
class DailyWorkoutStat {
  /// 対象日（時刻を切り捨てた年月日）。
  final DateTime date;

  /// 当日の総ボリューム合計（重量 × 回数 × セット数、単位: kg）。
  final double totalVolume;

  /// 当日の記録件数（種目数）。
  final int workoutCount;

  const DailyWorkoutStat({
    required this.date,
    this.totalVolume = 0,
    this.workoutCount = 0,
  });

  /// 当日に総ボリュームが正の筋トレ記録があるか。
  bool get hasRecord => totalVolume > 0;
}

/// 体重・体脂肪率推移グラフの1データ点。
class WeightTrendPoint {
  /// 対象日（時刻を切り捨てた年月日）。
  final DateTime date;

  /// 実際の計測・記録日時。
  final DateTime recordedAt;

  /// 体重（kg）。
  final double weightKg;

  /// 体脂肪率（%、未入力の場合は null）。
  final double? bodyFatPercent;

  /// 記録の出典（手入力 / ヘルスコネクト自動同期）。
  final WeightSource source;

  const WeightTrendPoint({
    required this.date,
    required this.recordedAt,
    required this.weightKg,
    this.bodyFatPercent,
    required this.source,
  });
}

/// 期間内の体重・体脂肪率推移と要約情報。
class WeightTrend {
  /// 古い順に並んだ体重データ点（1日1点、同日複数件は最新を採用）。
  final List<WeightTrendPoint> points;

  const WeightTrend({required this.points});

  /// データが1件以上あるか。
  bool get hasData => points.isNotEmpty;

  /// 期間内の最新データ点。
  WeightTrendPoint? get latest => points.isNotEmpty ? points.last : null;

  /// 期間内の体重変化量（最新値 − 期間最古値、単位: kg）。
  /// 比較対象となる2点未満の場合は null。
  double? get weightChangeKg =>
      points.length >= 2 ? points.last.weightKg - points.first.weightKg : null;

  /// 期間内で最新の体脂肪率（%、記録がなければ null）。
  double? get latestBodyFatPercent {
    for (var i = points.length - 1; i >= 0; i--) {
      final bodyFat = points[i].bodyFatPercent;
      if (bodyFat != null) {
        return bodyFat;
      }
    }
    return null;
  }

  /// 期間内の体脂肪率変化量（最新値 − 期間最古値、単位: %）。
  /// 体脂肪率が記録された点が2点未満の場合は null。
  double? get bodyFatChangePercent {
    double? first;
    double? last;
    var count = 0;
    for (final point in points) {
      final bodyFat = point.bodyFatPercent;
      if (bodyFat == null) {
        continue;
      }
      first ??= bodyFat;
      last = bodyFat;
      count += 1;
    }
    if (count < 2 || first == null || last == null) {
      return null;
    }
    return last - first;
  }
}

/// 対象期間内の平均値まとめ。
///
/// 「記録が途切れても気にしない」設計方針に合わせ、
/// 記録のないゼロ日に引っ張られて平均値が極端に低くならないよう
/// 「記録がある日」を対象にした1日平均を算出する。
class PeriodAverages {
  /// 記録日1日あたりの平均カロリー（kcal）。記録なしの場合は 0。
  final double averageCalories;

  /// 記録日1日あたりの平均タンパク質（g）。記録なしの場合は 0。
  final double averageProtein;

  /// 記録日1日あたりの平均脂質（g）。記録なしの場合は 0。
  final double averageFat;

  /// 記録日1日あたりの平均炭水化物（g）。記録なしの場合は 0。
  final double averageCarbs;

  /// 筋トレ実施日1日あたりの平均総ボリューム（kg）。記録なしの場合は 0。
  final double averageWorkoutVolume;

  /// 期間内の筋トレ総ボリューム合計（kg）。
  final double totalWorkoutVolume;

  /// 期間内で食事記録があった日数。
  final int recordedMealDays;

  /// 期間内で筋トレ記録があった日数。
  final int recordedWorkoutDays;

  const PeriodAverages({
    this.averageCalories = 0,
    this.averageProtein = 0,
    this.averageFat = 0,
    this.averageCarbs = 0,
    this.averageWorkoutVolume = 0,
    this.totalWorkoutVolume = 0,
    this.recordedMealDays = 0,
    this.recordedWorkoutDays = 0,
  });
}

/// 基準日 [referenceDate] を末尾とする直近 [days] 日分の日付一覧（古い順）を生成する純粋関数。
///
/// 夏時間や時刻ズレを避けるため、`Duration(days:)` ではなく年月日を直接加減する。
List<DateTime> buildDateRange(DateTime referenceDate, int days) {
  if (days <= 0) {
    return const [];
  }
  final end = dateOnly(referenceDate);
  return List<DateTime>.generate(days, (index) {
    final offset = (days - 1) - index;
    return DateTime(end.year, end.month, end.day - offset);
  });
}

/// 直近 [days] 日分の日別カロリー・PFC合計を算出する純粋関数。
///
/// 食事記録がない日は 0 として埋め、期間外（過去・未来）の記録は除外する。
/// 各栄養素は `Meal` の100gあたり値×数量の換算ゲッターから合算する。
List<DailyNutritionStat> aggregateDailyNutrition({
  required List<Meal> meals,
  required DateTime referenceDate,
  required int days,
}) {
  final dates = buildDateRange(referenceDate, days);
  if (dates.isEmpty) {
    return const [];
  }

  final start = dates.first;
  final end = dates.last;

  // 日付キーごとに栄養素を積み上げる
  final totalsByDate = <DateTime, _MutableNutrition>{};
  for (final meal in meals) {
    final day = dateOnly(meal.date);
    if (day.isBefore(start) || day.isAfter(end)) {
      continue;
    }
    final acc = totalsByDate.putIfAbsent(day, _MutableNutrition.new);
    acc.calories += meal.calories;
    acc.protein += meal.protein;
    acc.fat += meal.fat;
    acc.carbs += meal.carbs;
  }

  return dates.map((day) {
    final acc = totalsByDate[day];
    if (acc == null) {
      return DailyNutritionStat(date: day);
    }
    return DailyNutritionStat(
      date: day,
      calories: acc.calories,
      protein: acc.protein,
      fat: acc.fat,
      carbs: acc.carbs,
    );
  }).toList();
}

/// 直近 [days] 日分の日別筋トレ総ボリュームを算出する純粋関数。
///
/// 予定（planned）の種目は含めず、実績（done）の記録のみを集計する。
/// 自重種目は [bodyWeightKg] × 負荷係数の推定負荷ボリュームとして合算する。
/// 記録がない日は 0 として埋め、期間外（過去・未来）の記録は除外する。
List<DailyWorkoutStat> aggregateDailyWorkoutVolume({
  required List<Workout> workouts,
  required DateTime referenceDate,
  required int days,
  double bodyWeightKg = defaultAssumedBodyWeightKg,
}) {
  final dates = buildDateRange(referenceDate, days);
  if (dates.isEmpty) {
    return const [];
  }

  final start = dates.first;
  final end = dates.last;

  final totalsByDate = <DateTime, _MutableWorkout>{};
  for (final workout in workouts) {
    // グラフの筋トレボリュームは実績のみを集計対象とする
    if (!workout.isDone) {
      continue;
    }
    final day = dateOnly(workout.date);
    if (day.isBefore(start) || day.isAfter(end)) {
      continue;
    }
    final acc = totalsByDate.putIfAbsent(day, _MutableWorkout.new);
    acc.totalVolume += workout.effectiveVolume(bodyWeightKg: bodyWeightKg);
    acc.count += 1;
  }

  return dates.map((day) {
    final acc = totalsByDate[day];
    if (acc == null) {
      return DailyWorkoutStat(date: day);
    }
    return DailyWorkoutStat(
      date: day,
      totalVolume: acc.totalVolume,
      workoutCount: acc.count,
    );
  }).toList();
}

/// 直近 [days] 日分の体重・体脂肪率の推移を構築する純粋関数。
///
/// 手入力履歴（[manualRecords]）をベースに、ヘルスコネクトの最新値
/// （[latestHealthWeight]）が期間内に存在する場合は統合する。
/// 同じ日に複数の記録がある場合は記録日時が新しい方を採用し、
/// 同時刻のときはユーザーが明示的に入力した手入力を優先する。
WeightTrend buildWeightTrend({
  required List<WeightRecord> manualRecords,
  WeightRecord? latestHealthWeight,
  required DateTime referenceDate,
  required int days,
}) {
  final dates = buildDateRange(referenceDate, days);
  if (dates.isEmpty) {
    return const WeightTrend(points: []);
  }

  final start = dates.first;
  final end = dates.last;

  // 期間内の手入力履歴と、ヘルスコネクト最新値（期間内の場合）をまとめる
  final candidates = <WeightRecord>[
    for (final record in manualRecords)
      if (!_isOutsideRange(dateOnly(record.recordedAt), start, end)) record,
    if (latestHealthWeight != null &&
        !_isOutsideRange(dateOnly(latestHealthWeight.recordedAt), start, end))
      latestHealthWeight,
  ];

  if (candidates.isEmpty) {
    return const WeightTrend(points: []);
  }

  // 同日の複数記録は新しい方（同時刻なら手入力優先）に集約する
  final latestByDay = <DateTime, WeightRecord>{};
  for (final record in candidates) {
    final day = dateOnly(record.recordedAt);
    final existing = latestByDay[day];
    if (existing == null || _shouldReplaceWeightRecord(existing, record)) {
      latestByDay[day] = record;
    }
  }

  final sortedDays = latestByDay.keys.toList()..sort();
  final points = sortedDays.map((day) {
    final record = latestByDay[day]!;
    return WeightTrendPoint(
      date: day,
      recordedAt: record.recordedAt,
      weightKg: record.weightKg,
      bodyFatPercent: record.bodyFatPercent,
      source: record.source,
    );
  }).toList();

  return WeightTrend(points: points);
}

/// 日別集計結果から期間平均（カロリー・タンパク質・脂質・炭水化物・筋トレボリューム）を
/// 算出する純粋関数。
PeriodAverages calculatePeriodAverages({
  required List<DailyNutritionStat> dailyNutrition,
  required List<DailyWorkoutStat> dailyWorkouts,
}) {
  var totalCalories = 0.0;
  var totalProtein = 0.0;
  var totalFat = 0.0;
  var totalCarbs = 0.0;
  var mealDays = 0;

  for (final stat in dailyNutrition) {
    if (!stat.hasRecord) {
      continue;
    }
    totalCalories += stat.calories;
    totalProtein += stat.protein;
    totalFat += stat.fat;
    totalCarbs += stat.carbs;
    mealDays += 1;
  }

  var totalVolume = 0.0;
  var workoutDays = 0;

  for (final stat in dailyWorkouts) {
    if (!stat.hasRecord) {
      continue;
    }
    totalVolume += stat.totalVolume;
    workoutDays += 1;
  }

  return PeriodAverages(
    averageCalories: mealDays > 0 ? totalCalories / mealDays : 0.0,
    averageProtein: mealDays > 0 ? totalProtein / mealDays : 0.0,
    averageFat: mealDays > 0 ? totalFat / mealDays : 0.0,
    averageCarbs: mealDays > 0 ? totalCarbs / mealDays : 0.0,
    averageWorkoutVolume: workoutDays > 0 ? totalVolume / workoutDays : 0.0,
    totalWorkoutVolume: totalVolume,
    recordedMealDays: mealDays,
    recordedWorkoutDays: workoutDays,
  );
}

bool _isOutsideRange(DateTime day, DateTime start, DateTime end) {
  return day.isBefore(start) || day.isAfter(end);
}

bool _shouldReplaceWeightRecord(WeightRecord existing, WeightRecord candidate) {
  final compare = candidate.recordedAt.compareTo(existing.recordedAt);
  if (compare != 0) {
    return compare > 0;
  }
  // 完全に同時刻なら手入力を優先する
  return candidate.source == WeightSource.manual &&
      existing.source != WeightSource.manual;
}

class _MutableNutrition {
  double calories = 0;
  double protein = 0;
  double fat = 0;
  double carbs = 0;
}

class _MutableWorkout {
  double totalVolume = 0;
  int count = 0;
}

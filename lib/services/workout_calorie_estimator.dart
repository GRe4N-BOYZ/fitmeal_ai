import '../models/weight_record.dart';
import '../models/workout.dart';
import '../models/workout_preset.dart';

/// 消費カロリー・自重負荷の推定に用いる体重の解決結果。
///
/// 手入力およびヘルスコネクトの最新体重があればそれを使用し、
/// 未登録の場合は標準体重（65kg）を仮定したうえで [isAssumed] を true にする。
class ResolvedBodyWeight {
  final double weightKg;

  /// 体重記録が無く 65kg を仮定している場合は true。
  final bool isAssumed;

  /// 実測体重の出典（仮定値の場合は null）。
  final WeightSource? source;

  const ResolvedBodyWeight({
    required this.weightKg,
    required this.isAssumed,
    this.source,
  });

  /// 体重未登録時の既定値（65kg 仮定）。
  const ResolvedBodyWeight.assumed()
    : weightKg = defaultAssumedBodyWeightKg,
      isAssumed = true,
      source = null;

  /// UI に根拠として明記するための短い注記ラベル。
  String get noteLabel {
    if (isAssumed) {
      return '体重${defaultAssumedBodyWeightKg.toStringAsFixed(0)}kg仮定';
    }
    final sourceLabel = source?.label;
    final formatted = weightKg.toStringAsFixed(1);
    return sourceLabel != null
        ? '体重${formatted}kg（$sourceLabel）'
        : '体重${formatted}kg';
  }
}

/// 手入力履歴とヘルスコネクト履歴から、推定に使う最新体重を解決する純粋関数。
///
/// 記録が1件もない場合は 65kg 仮定（[ResolvedBodyWeight.assumed]）を返す。
ResolvedBodyWeight resolveBodyWeightForEstimation({
  List<WeightRecord> manualRecords = const [],
  List<WeightRecord> healthRecords = const [],
}) {
  final summary = resolveWeightSummary(
    manualRecords: manualRecords,
    healthRecords: healthRecords,
  );
  if (summary == null || summary.latest.weightKg <= 0) {
    return const ResolvedBodyWeight.assumed();
  }
  return ResolvedBodyWeight(
    weightKg: summary.latest.weightKg,
    isAssumed: false,
    source: summary.latest.source,
  );
}

/// 1種目あたりの推定消費カロリー計算結果。
class WorkoutCalorieEstimate {
  /// 推定消費カロリー（kcal）。
  final double calories;

  /// 計算に用いた METs 目安。
  final double mets;

  /// 計算に用いた推定所要時間（分、動作時間＋セット間休憩の目安）。
  final double durationMinutes;

  /// 計算に用いた体重（実測または65kg仮定）。
  final ResolvedBodyWeight bodyWeight;

  const WorkoutCalorieEstimate({
    required this.calories,
    required this.mets,
    required this.durationMinutes,
    required this.bodyWeight,
  });

  /// 表示用の整数 kcal（四捨五入）。
  int get roundedCalories => calories.round();
}

/// 1日分の実績トレーニング（筋トレ・有酸素）の推定消費カロリー合計。
class DailyWorkoutCalorieSummary {
  /// 当日の実績トレーニングの推定消費カロリー合計（kcal）。
  final double totalCalories;

  /// 当日の実績トレーニングの推定所要時間合計（分）。
  final double totalDurationMinutes;

  /// 集計対象となった実績種目数。
  final int doneWorkoutCount;

  /// 計算に用いた体重情報。
  final ResolvedBodyWeight bodyWeight;

  /// 集計対象に筋トレ種目が含まれるか。
  final bool hasStrength;

  /// 集計対象に有酸素種目が含まれるか。
  final bool hasCardio;

  const DailyWorkoutCalorieSummary({
    required this.totalCalories,
    required this.totalDurationMinutes,
    required this.doneWorkoutCount,
    required this.bodyWeight,
    this.hasStrength = false,
    this.hasCardio = false,
  });

  bool get hasEstimate => doneWorkoutCount > 0 && totalCalories > 0;

  int get roundedCalories => totalCalories.round();

  /// ホーム画面等の内訳・注記に表示する種別ラベル。
  /// 筋トレのみなら「筋トレ」、有酸素のみなら「有酸素」、混在なら「運動」を返す。
  String get sourceCategoryLabel {
    if (hasCardio && hasStrength) {
      return '運動';
    }
    if (hasCardio) {
      return '有酸素';
    }
    return '筋トレ';
  }
}

/// ホーム画面の消費カロリー表示・収支計算で、ヘルスコネクト実測値と
/// 運動（筋トレ・有酸素）の推定消費カロリーを統合した結果。
class DailyBurnedCaloriesResolution {
  /// 収支計算および消費カロリーカードに表示する値（両方なければ null）。
  final double? displayBurnedCalories;

  /// ヘルスコネクトの消費カロリーが無く、運動推定値のみを表示している場合 true。
  final bool isEstimatedOnly;

  /// 当日の実績運動から算出した推定消費カロリー（kcal）。
  final double workoutEstimatedCalories;

  /// 推定に用いた体重情報。
  final ResolvedBodyWeight bodyWeight;

  /// 推定元の種別ラベル（「筋トレ」「有酸素」「運動」）。
  final String estimateSourceLabel;

  const DailyBurnedCaloriesResolution({
    required this.displayBurnedCalories,
    required this.isEstimatedOnly,
    required this.workoutEstimatedCalories,
    required this.bodyWeight,
    this.estimateSourceLabel = '筋トレ',
  });

  bool get hasBurnedCalories =>
      displayBurnedCalories != null && displayBurnedCalories! > 0;

  bool get hasWorkoutEstimate => workoutEstimatedCalories > 0;
}

/// 種目・回数・セット数から推定所要時間（分）を算出する純粋関数。
///
/// 「1レップあたりの動作時間 × 回数 × セット数」に「セット間の休憩目安」を加え、
/// METs ベースのレジスタンストレーニング消費カロリー計算に用いる。
double estimateWorkoutDurationMinutes({
  required String exerciseName,
  required int reps,
  required int sets,
}) {
  if (reps <= 0 || sets <= 0) {
    return 0.0;
  }
  final timing = resolveExerciseTiming(exerciseName);
  final activeSeconds = reps * timing.secondsPerRep * sets;
  final restSeconds = sets > 1 ? (sets - 1) * timing.restSecondsPerSet : 0;
  final minutes = (activeSeconds + restSeconds) / 60.0;
  return minutes < 0.5 ? 0.5 : minutes;
}

/// 種目・回数・セット数と体重から推定消費カロリーを算出する純粋関数。
///
/// 標準計算式（厚生労働省・ACSM）:
/// `消費カロリー (kcal) = METs × 体重 (kg) × 時間 (時間) × 1.05`
WorkoutCalorieEstimate estimateExerciseCalories({
  required String exerciseName,
  required int reps,
  required int sets,
  ResolvedBodyWeight bodyWeight = const ResolvedBodyWeight.assumed(),
}) {
  final mets = resolveExerciseMets(exerciseName);
  final durationMinutes = estimateWorkoutDurationMinutes(
    exerciseName: exerciseName,
    reps: reps,
    sets: sets,
  );
  final safeWeight = bodyWeight.weightKg > 0
      ? bodyWeight.weightKg
      : defaultAssumedBodyWeightKg;
  final calories = mets * safeWeight * (durationMinutes / 60.0) * 1.05;

  return WorkoutCalorieEstimate(
    calories: calories,
    mets: mets,
    durationMinutes: durationMinutes,
    bodyWeight: bodyWeight,
  );
}

/// 有酸素運動の種目・実施時間（分）・体重から推定消費カロリーを算出する純粋関数。
///
/// 標準計算式（厚生労働省・ACSM）:
/// `消費カロリー (kcal) = METs × 体重 (kg) × 時間 (時間) × 1.05`
WorkoutCalorieEstimate estimateCardioCalories({
  required String exerciseName,
  required int durationMinutes,
  ResolvedBodyWeight bodyWeight = const ResolvedBodyWeight.assumed(),
}) {
  final mets = resolveExerciseMets(exerciseName, isCardio: true);
  final safeMinutes = durationMinutes > 0 ? durationMinutes.toDouble() : 0.0;
  final safeWeight = bodyWeight.weightKg > 0
      ? bodyWeight.weightKg
      : defaultAssumedBodyWeightKg;
  final calories = mets * safeWeight * (safeMinutes / 60.0) * 1.05;

  return WorkoutCalorieEstimate(
    calories: calories,
    mets: mets,
    durationMinutes: safeMinutes,
    bodyWeight: bodyWeight,
  );
}

/// 1件の [Workout] から推定消費カロリーを算出する純粋関数。
/// 有酸素運動は入力時間（分）を使い、筋トレは回数・セットから推定した時間を使う。
WorkoutCalorieEstimate estimateWorkoutCalories(
  Workout workout, {
  ResolvedBodyWeight bodyWeight = const ResolvedBodyWeight.assumed(),
}) {
  if (workout.isCardio) {
    return estimateCardioCalories(
      exerciseName: workout.exerciseName,
      durationMinutes: workout.durationMinutes ?? 0,
      bodyWeight: bodyWeight,
    );
  }
  return estimateExerciseCalories(
    exerciseName: workout.exerciseName,
    reps: workout.reps,
    sets: workout.sets,
    bodyWeight: bodyWeight,
  );
}

/// 対象日のトレーニング一覧から、実績（done）のみの推定消費カロリー合計を算出する純粋関数。
/// 予定（planned）のままの種目は消費カロリーに含めない。
DailyWorkoutCalorieSummary estimateDailyWorkoutCalories(
  List<Workout> workouts, {
  ResolvedBodyWeight bodyWeight = const ResolvedBodyWeight.assumed(),
}) {
  var totalCalories = 0.0;
  var totalMinutes = 0.0;
  var doneCount = 0;
  var hasStrength = false;
  var hasCardio = false;

  for (final workout in workouts) {
    if (!workout.isDone) {
      continue;
    }
    final estimate = estimateWorkoutCalories(workout, bodyWeight: bodyWeight);
    totalCalories += estimate.calories;
    totalMinutes += estimate.durationMinutes;
    doneCount += 1;
    if (workout.isCardio) {
      hasCardio = true;
    } else {
      hasStrength = true;
    }
  }

  return DailyWorkoutCalorieSummary(
    totalCalories: totalCalories,
    totalDurationMinutes: totalMinutes,
    doneWorkoutCount: doneCount,
    bodyWeight: bodyWeight,
    hasStrength: hasStrength,
    hasCardio: hasCardio,
  );
}

/// ホーム画面の消費カロリー・収支表示向けに、ヘルスコネクト実測値と運動推定値を解決する純粋関数。
///
/// - ヘルスコネクトの消費カロリーがある場合は二重計上を避けて実測値を主値とし、
///   運動推定値は内訳の参考表示として返す。
/// - ヘルスコネクト未連携でも当日の実績運動があれば、推定消費カロリーを
///   「推定」表示付きで収支へ連携する。
/// - どちらも無ければ null を返し、従来どおり未連携として扱う。
DailyBurnedCaloriesResolution resolveDailyBurnedCalories({
  required double? healthBurnedCalories,
  required DailyWorkoutCalorieSummary workoutEstimate,
}) {
  final hasHealth = healthBurnedCalories != null && healthBurnedCalories > 0;
  if (hasHealth) {
    return DailyBurnedCaloriesResolution(
      displayBurnedCalories: healthBurnedCalories,
      isEstimatedOnly: false,
      workoutEstimatedCalories: workoutEstimate.totalCalories,
      bodyWeight: workoutEstimate.bodyWeight,
      estimateSourceLabel: workoutEstimate.sourceCategoryLabel,
    );
  }

  if (workoutEstimate.hasEstimate) {
    return DailyBurnedCaloriesResolution(
      displayBurnedCalories: workoutEstimate.totalCalories,
      isEstimatedOnly: true,
      workoutEstimatedCalories: workoutEstimate.totalCalories,
      bodyWeight: workoutEstimate.bodyWeight,
      estimateSourceLabel: workoutEstimate.sourceCategoryLabel,
    );
  }

  return DailyBurnedCaloriesResolution(
    displayBurnedCalories: null,
    isEstimatedOnly: false,
    workoutEstimatedCalories: 0.0,
    bodyWeight: workoutEstimate.bodyWeight,
    estimateSourceLabel: workoutEstimate.sourceCategoryLabel,
  );
}

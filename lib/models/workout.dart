import 'meal.dart';
import 'workout_preset.dart';

/// 筋トレ記録の状態（予定 / 実績）。
///
/// 「やろうと登録したもの（予定）」と「実際に実施したもの（実績）」を分離し、
/// ギャップと達成率を算出するために用いる。
enum WorkoutStatus {
  planned('予定'),
  done('実績');

  final String label;

  const WorkoutStatus(this.label);

  /// 保存文字列から状態を復元する。
  /// 旧データ（status キーなし）や未知の値は後方互換のため実績として扱う。
  static WorkoutStatus fromName(String? value) {
    if (value == 'planned') {
      return WorkoutStatus.planned;
    }
    return WorkoutStatus.done;
  }
}

class Workout {
  final String exerciseName;

  /// 使用重量（kg）。自重種目の場合は追加重量（加重なしなら 0.0）。有酸素種目では 0.0。
  final double weight;
  final int reps;
  final int sets;
  final int rir;
  final DateTime date;

  /// 自重種目かどうか（既存データ互換のためデフォルトは false）。
  /// 自重種目は重量入力を任意とし、合計回数（回数×セット）や
  /// 体重×負荷係数の推定負荷でボリューム比較・達成率計算を行う。
  final bool isBodyweight;

  /// 有酸素運動かどうか（既存データ互換のためデフォルトは false）。
  /// 有酸素運動は時間（分）と任意で距離（km）を記録し、
  /// 消費カロリーは METs × 体重 × 時間 で推定、育成は stamina に寄与する。
  final bool isCardio;

  /// 有酸素運動の実施時間（分）。筋トレ種目では null。
  final int? durationMinutes;

  /// 有酸素運動の移動距離（km、任意）。未入力または筋トレ種目では null。
  final double? distanceKm;

  /// 記録の状態（既存データ互換のためデフォルトは実績）。
  final WorkoutStatus status;

  /// 予定から実績へ切り替えた際に元の予定値を保持するためのフィールド。
  /// 予定なし（直接実績登録・旧データ）の場合は null。
  final double? plannedWeight;
  final int? plannedReps;
  final int? plannedSets;
  final int? plannedRir;
  final int? plannedDurationMinutes;
  final double? plannedDistanceKm;

  const Workout({
    required this.exerciseName,
    this.weight = 0.0,
    this.reps = 0,
    this.sets = 0,
    this.rir = 0,
    required this.date,
    this.isBodyweight = false,
    this.isCardio = false,
    this.durationMinutes,
    this.distanceKm,
    this.status = WorkoutStatus.done,
    this.plannedWeight,
    this.plannedReps,
    this.plannedSets,
    this.plannedRir,
    this.plannedDurationMinutes,
    this.plannedDistanceKm,
  });

  /// 予定状態かどうか。
  bool get isPlanned => status == WorkoutStatus.planned;

  /// 実績状態かどうか。
  bool get isDone => status == WorkoutStatus.done;

  /// 予定情報を持つかどうか（予定のまま、または予定から実績へ完了した記録）。
  bool get hasPlan =>
      isPlanned ||
      (isCardio
          ? plannedDurationMinutes != null
          : (plannedWeight != null &&
                plannedReps != null &&
                plannedSets != null));

  /// 有酸素運動の実施時間（分）。非有酸素・未設定では 0。
  int get effectiveDurationMinutes => isCardio ? (durationMinutes ?? 0) : 0;

  /// 予定の有酸素時間（分）。非有酸素・予定なしの直接実績では null。
  int? get plannedDuration {
    if (!isCardio) {
      return null;
    }
    if (isPlanned) {
      return durationMinutes;
    }
    return plannedDurationMinutes;
  }

  /// 実績の有酸素時間（分）。未実施の予定または非有酸素は 0。
  int get actualDurationMinutes =>
      (isCardio && isDone) ? (durationMinutes ?? 0) : 0;

  /// 予定時間と実績時間の差（実績 − 予定、分）。予定なしまたは非有酸素は null。
  int? get durationGap {
    final target = plannedDuration;
    if (target == null) {
      return null;
    }
    return actualDurationMinutes - target;
  }

  /// 予定の有酸素距離（km）。非有酸素・未設定では null。
  double? get plannedDistance {
    if (!isCardio) {
      return null;
    }
    if (isPlanned) {
      return distanceKm;
    }
    return plannedDistanceKm;
  }

  /// 合計回数（回数 × セット数）。自重種目のシンプルな比較指標として用いる。
  int get totalReps => isCardio ? 0 : reps * sets;

  /// 予定の合計回数（回数 × セット数）。予定を持たない直接実績・有酸素では null。
  int? get plannedTotalReps {
    if (isCardio) {
      return null;
    }
    if (isPlanned) {
      return totalReps;
    }
    if (plannedReps != null && plannedSets != null) {
      return plannedReps! * plannedSets!;
    }
    return null;
  }

  /// 実績の合計回数。未実施の予定・有酸素は 0。
  int get actualTotalReps => (isDone && !isCardio) ? totalReps : 0;

  /// 予定合計回数と実績合計回数の差（実績 − 予定）。予定なしなら null。
  int? get repsGap {
    final target = plannedTotalReps;
    if (target == null) {
      return null;
    }
    return actualTotalReps - target;
  }

  /// 自重種目の体重負荷係数（非自重種目・有酸素では 0.0）。
  double get bodyweightFactor =>
      (isBodyweight && !isCardio) ? resolveBodyweightFactor(exerciseName) : 0.0;

  /// この種目の現在値に基づく生ボリューム（重量 × 回数 × セット数）。有酸素では 0.0。
  double get volume => isCardio ? 0.0 : weight * reps * sets;

  /// 1回あたりの推定負荷重量（kg）。
  /// 有酸素種目は 0.0、非自重種目は [weight]、自重種目は「体重 × 負荷係数 + 追加重量」を返す。
  double estimatedLoadKg({
    double bodyWeightKg = defaultAssumedBodyWeightKg,
  }) {
    if (isCardio) {
      return 0.0;
    }
    if (!isBodyweight) {
      return weight;
    }
    final safeBodyWeight = bodyWeightKg > 0
        ? bodyWeightKg
        : defaultAssumedBodyWeightKg;
    return safeBodyWeight * bodyweightFactor + weight;
  }

  /// 比較・集計に使う有効ボリューム（kg）。
  /// 有酸素種目は 0.0、非自重種目は [volume] と同一、
  /// 自重種目は「推定負荷重量 × 回数 × セット数」を返す。
  double effectiveVolume({
    double bodyWeightKg = defaultAssumedBodyWeightKg,
  }) {
    if (isCardio) {
      return 0.0;
    }
    if (!isBodyweight) {
      return volume;
    }
    return estimatedLoadKg(bodyWeightKg: bodyWeightKg) * reps * sets;
  }

  /// 予定有効ボリューム（kg）。予定を持たない直接実績記録・有酸素では null。
  double? plannedEffectiveVolume({
    double bodyWeightKg = defaultAssumedBodyWeightKg,
  }) {
    if (isCardio) {
      return null;
    }
    if (isPlanned) {
      return effectiveVolume(bodyWeightKg: bodyWeightKg);
    }
    if (plannedWeight != null && plannedReps != null && plannedSets != null) {
      if (!isBodyweight) {
        return plannedWeight! * plannedReps! * plannedSets!;
      }
      final safeBodyWeight = bodyWeightKg > 0
          ? bodyWeightKg
          : defaultAssumedBodyWeightKg;
      final plannedLoad = safeBodyWeight * bodyweightFactor + plannedWeight!;
      return plannedLoad * plannedReps! * plannedSets!;
    }
    return null;
  }

  /// 実績有効ボリューム（kg）。予定のまま未実施の種目・有酸素は 0。
  double actualEffectiveVolume({
    double bodyWeightKg = defaultAssumedBodyWeightKg,
  }) {
    return (isDone && !isCardio)
        ? effectiveVolume(bodyWeightKg: bodyWeightKg)
        : 0.0;
  }

  /// 種目ごとの予定有効ボリュームと実績有効ボリュームの差（実績 − 予定）。
  double? effectiveVolumeGap({
    double bodyWeightKg = defaultAssumedBodyWeightKg,
  }) {
    final target = plannedEffectiveVolume(bodyWeightKg: bodyWeightKg);
    if (target == null) {
      return null;
    }
    return actualEffectiveVolume(bodyWeightKg: bodyWeightKg) - target;
  }

  /// 予定ボリューム（kg）。予定を持たない直接実績記録では null。
  /// 自重種目では標準体重ベースの推定負荷ボリュームを返す。
  double? get plannedVolume => plannedEffectiveVolume();

  /// 実績ボリューム（kg）。予定のまま未実施の種目は 0。
  double get actualVolume => actualEffectiveVolume();

  /// 種目ごとの予定ボリュームと実績ボリュームの差（実績 − 予定）。
  /// 予定を持たない直接実績記録では null。
  double? get volumeGap => calculateWorkoutVolumeGap(this);

  /// 予定として登録された種目を実績へ切り替えた新しい [Workout] を返す。
  /// 切り替え前の予定値を [plannedWeight] / [plannedDurationMinutes] 等へ保存し、
  /// ギャップ比較に使えるようにする。
  Workout completeAsActual({
    double? weight,
    int? reps,
    int? sets,
    int? rir,
    bool? isBodyweight,
    bool? isCardio,
    int? durationMinutes,
    double? distanceKm,
    bool clearDistanceKm = false,
    DateTime? date,
  }) {
    final keepPlan = hasPlan;
    final resolvedCardio = isCardio ?? this.isCardio;
    final resolvedBodyweight = resolvedCardio
        ? false
        : (isBodyweight ?? this.isBodyweight);
    final resolvedDistance = clearDistanceKm
        ? null
        : (distanceKm ?? this.distanceKm);

    if (resolvedCardio) {
      return Workout(
        exerciseName: exerciseName,
        weight: 0.0,
        reps: 0,
        sets: 0,
        rir: 0,
        date: date ?? this.date,
        isBodyweight: false,
        isCardio: true,
        durationMinutes: durationMinutes ?? this.durationMinutes,
        distanceKm: resolvedDistance,
        status: WorkoutStatus.done,
        plannedDurationMinutes: keepPlan
            ? (plannedDurationMinutes ?? this.durationMinutes)
            : null,
        plannedDistanceKm: keepPlan
            ? (plannedDistanceKm ?? this.distanceKm)
            : null,
      );
    }

    return Workout(
      exerciseName: exerciseName,
      weight: weight ?? this.weight,
      reps: reps ?? this.reps,
      sets: sets ?? this.sets,
      rir: rir ?? this.rir,
      date: date ?? this.date,
      isBodyweight: resolvedBodyweight,
      isCardio: false,
      status: WorkoutStatus.done,
      plannedWeight: keepPlan ? (plannedWeight ?? this.weight) : null,
      plannedReps: keepPlan ? (plannedReps ?? this.reps) : null,
      plannedSets: keepPlan ? (plannedSets ?? this.sets) : null,
      plannedRir: keepPlan ? (plannedRir ?? this.rir) : null,
    );
  }

  Workout copyWith({
    String? exerciseName,
    double? weight,
    int? reps,
    int? sets,
    int? rir,
    DateTime? date,
    bool? isBodyweight,
    bool? isCardio,
    int? durationMinutes,
    double? distanceKm,
    bool clearDistanceKm = false,
    WorkoutStatus? status,
    double? plannedWeight,
    int? plannedReps,
    int? plannedSets,
    int? plannedRir,
    int? plannedDurationMinutes,
    double? plannedDistanceKm,
  }) {
    final resolvedCardio = isCardio ?? this.isCardio;
    return Workout(
      exerciseName: exerciseName ?? this.exerciseName,
      weight: weight ?? this.weight,
      reps: reps ?? this.reps,
      sets: sets ?? this.sets,
      rir: rir ?? this.rir,
      date: date ?? this.date,
      isBodyweight: resolvedCardio ? false : (isBodyweight ?? this.isBodyweight),
      isCardio: resolvedCardio,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      distanceKm: clearDistanceKm ? null : (distanceKm ?? this.distanceKm),
      status: status ?? this.status,
      plannedWeight: plannedWeight ?? this.plannedWeight,
      plannedReps: plannedReps ?? this.plannedReps,
      plannedSets: plannedSets ?? this.plannedSets,
      plannedRir: plannedRir ?? this.plannedRir,
      plannedDurationMinutes:
          plannedDurationMinutes ?? this.plannedDurationMinutes,
      plannedDistanceKm: plannedDistanceKm ?? this.plannedDistanceKm,
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'exerciseName': exerciseName,
      'weight': weight,
      'reps': reps,
      'sets': sets,
      'rir': rir,
      'date': date.toIso8601String(),
    };

    // 既存データ形式との完全な互換性を保つため、非自重・非有酸素の通常実績記録（予定なし）では
    // 従来どおり6キーのみを出力し、自重・有酸素・予定・予定由来実績のみ追加キーを書き出す。
    if (isCardio) {
      map['isCardio'] = true;
      if (durationMinutes != null) {
        map['durationMinutes'] = durationMinutes;
      }
      if (distanceKm != null) {
        map['distanceKm'] = distanceKm;
      }
    } else if (isBodyweight) {
      map['isBodyweight'] = true;
    }

    final hasPlanMetadata =
        plannedWeight != null ||
        plannedReps != null ||
        plannedSets != null ||
        plannedRir != null ||
        plannedDurationMinutes != null ||
        plannedDistanceKm != null;
    if (status != WorkoutStatus.done || hasPlanMetadata) {
      map['status'] = status.name;
      if (plannedWeight != null) {
        map['plannedWeight'] = plannedWeight;
      }
      if (plannedReps != null) {
        map['plannedReps'] = plannedReps;
      }
      if (plannedSets != null) {
        map['plannedSets'] = plannedSets;
      }
      if (plannedRir != null) {
        map['plannedRir'] = plannedRir;
      }
      if (plannedDurationMinutes != null) {
        map['plannedDurationMinutes'] = plannedDurationMinutes;
      }
      if (plannedDistanceKm != null) {
        map['plannedDistanceKm'] = plannedDistanceKm;
      }
    }

    return map;
  }

  factory Workout.fromMap(Map<String, dynamic> map) {
    final exerciseName = map['exerciseName'] as String;
    final isCardio = map['isCardio'] == true;
    final weight = (map['weight'] as num?)?.toDouble() ?? 0.0;
    // 旧データ（isBodyweight キーなし）でも、アブローラー等の自重種目が 0kg で
    // 保存されていた場合は自重種目として扱い、ボリューム比較できるようにする。
    final isBodyweight = isCardio
        ? false
        : (map.containsKey('isBodyweight')
              ? map['isBodyweight'] == true
              : (weight == 0 && inferIsBodyweightExercise(exerciseName)));

    return Workout(
      exerciseName: exerciseName,
      weight: weight,
      reps: (map['reps'] as num?)?.toInt() ?? 0,
      sets: (map['sets'] as num?)?.toInt() ?? 0,
      rir: (map['rir'] as num?)?.toInt() ?? 0,
      date: DateTime.parse(map['date'] as String),
      isBodyweight: isBodyweight,
      isCardio: isCardio,
      durationMinutes: (map['durationMinutes'] as num?)?.toInt(),
      distanceKm: (map['distanceKm'] as num?)?.toDouble(),
      status: WorkoutStatus.fromName(map['status'] as String?),
      plannedWeight: (map['plannedWeight'] as num?)?.toDouble(),
      plannedReps: (map['plannedReps'] as num?)?.toInt(),
      plannedSets: (map['plannedSets'] as num?)?.toInt(),
      plannedRir: (map['plannedRir'] as num?)?.toInt(),
      plannedDurationMinutes:
          (map['plannedDurationMinutes'] as num?)?.toInt(),
      plannedDistanceKm: (map['plannedDistanceKm'] as num?)?.toDouble(),
    );
  }
}

/// 1日分の予定・実績ボリュームと達成率・ギャップを集計した値オブジェクト。
class DailyWorkoutProgress {
  /// 予定ボリューム合計（kg）。自重種目は推定負荷で合算する。
  final double plannedVolume;

  /// 実績ボリューム合計（kg）。実績（done）状態の種目のみの合算。
  final double actualVolume;

  /// 予定として登録された種目数（未実施 + 予定から完了）。
  final int plannedCount;

  /// 未実施のまま残っている予定種目数。
  final int remainingPlannedCount;

  /// 実績として完了している種目数。
  final int doneCount;

  /// 実績として完了している合計セット数。
  final int doneSets;

  /// 予定の合計回数（回数 × セット数の合算）。
  final int plannedTotalReps;

  /// 実績の合計回数（回数 × セット数の合算）。
  final int actualTotalReps;

  /// 自重種目が1件以上含まれるか（推定負荷を含むかどうかの表示制御用）。
  final bool hasBodyweight;

  /// 対象日の全種目が自重種目のみかどうか。
  final bool isBodyweightOnly;

  /// 有酸素運動の予定時間合計（分）。
  final int plannedCardioMinutes;

  /// 有酸素運動の実績時間合計（分）。
  final int actualCardioMinutes;

  /// 有酸素運動の実績距離合計（km）。
  final double actualCardioDistanceKm;

  /// 予定として登録された筋トレ種目数。
  final int strengthPlannedCount;

  /// 予定として登録された有酸素種目数。
  final int cardioPlannedCount;

  /// 有酸素種目が1件以上含まれるか。
  final bool hasCardio;

  /// 対象日の全種目が有酸素種目のみかどうか。
  final bool isCardioOnly;

  const DailyWorkoutProgress({
    required this.plannedVolume,
    required this.actualVolume,
    required this.plannedCount,
    required this.remainingPlannedCount,
    required this.doneCount,
    required this.doneSets,
    this.plannedTotalReps = 0,
    this.actualTotalReps = 0,
    this.hasBodyweight = false,
    this.isBodyweightOnly = false,
    this.plannedCardioMinutes = 0,
    this.actualCardioMinutes = 0,
    this.actualCardioDistanceKm = 0.0,
    this.strengthPlannedCount = 0,
    this.cardioPlannedCount = 0,
    this.hasCardio = false,
    this.isCardioOnly = false,
  });

  /// 当日に予定が1件以上存在するか。
  bool get hasPlan => plannedCount > 0;

  /// 当日のボリューム差（実績合計 − 予定合計）。予定ボリュームが0以下なら null。
  double? get volumeGap =>
      plannedVolume > 0 ? actualVolume - plannedVolume : null;

  /// 当日の合計回数差（実績合計回数 − 予定合計回数）。予定回数が0以下なら null。
  int? get repsGap =>
      plannedTotalReps > 0 ? actualTotalReps - plannedTotalReps : null;

  /// 当日の有酸素時間差（実績合計分 − 予定合計分）。予定時間が0以下なら null。
  int? get cardioDurationGap => plannedCardioMinutes > 0
      ? actualCardioMinutes - plannedCardioMinutes
      : null;

  /// 当日の達成率。
  /// - 筋トレ予定のみ: 実績ボリューム合計 ÷ 予定ボリューム合計（0kg予定時は回数ベースへフォールバック）
  /// - 有酸素予定のみ: 実績有酸素時間 ÷ 予定有酸素時間
  /// - 混在日: それぞれの達成率を予定種目数で加重平均する
  double? get achievementRate {
    final strengthByVolume = calculateAchievementRate(
      actualVolume: actualVolume,
      plannedVolume: plannedVolume,
    );
    final strengthRate =
        strengthByVolume ??
        (plannedTotalReps > 0 ? actualTotalReps / plannedTotalReps : null);
    final cardioRate = plannedCardioMinutes > 0
        ? actualCardioMinutes / plannedCardioMinutes
        : null;

    if (strengthRate != null && cardioRate != null) {
      final totalPlanned = strengthPlannedCount + cardioPlannedCount;
      if (totalPlanned > 0) {
        return (strengthRate * strengthPlannedCount +
                cardioRate * cardioPlannedCount) /
            totalPlanned;
      }
    }
    return strengthRate ?? cardioRate;
  }

  /// 達成率のパーセント表記（四捨五入、例: 0.8 -> 80）。算出不可なら null。
  int? get achievementPercent =>
      achievementRate != null ? (achievementRate! * 100).round() : null;
}

/// 指定した日付に一致するトレーニング記録だけを絞り込んで返す純粋関数。
List<Workout> filterWorkoutsByDate(
  List<Workout> workouts,
  DateTime targetDate,
) {
  return workouts
      .where((workout) => isSameDate(workout.date, targetDate))
      .toList();
}

/// 実績（done）のトレーニング記録の総ボリューム合計（kg）を返す純粋関数。
/// 予定（planned）のままの種目は実績ボリュームに含めない。
double calculateTotalVolume(
  List<Workout> workouts, {
  double bodyWeightKg = defaultAssumedBodyWeightKg,
}) {
  return calculateActualVolume(workouts, bodyWeightKg: bodyWeightKg);
}

/// 実績（done）の総ボリューム合計（kg）を返す純粋関数。
/// 自重種目は [bodyWeightKg] × 負荷係数の推定負荷で合算する。
double calculateActualVolume(
  List<Workout> workouts, {
  double bodyWeightKg = defaultAssumedBodyWeightKg,
}) {
  return workouts
      .where((workout) => workout.isDone)
      .fold<double>(
        0.0,
        (sum, workout) =>
            sum + workout.effectiveVolume(bodyWeightKg: bodyWeightKg),
      );
}

/// 予定ボリューム合計（kg）を返す純粋関数。
/// 未実施の予定と、予定から実績へ完了した種目の元予定ボリュームを合算する。
double calculatePlannedVolume(
  List<Workout> workouts, {
  double bodyWeightKg = defaultAssumedBodyWeightKg,
}) {
  return workouts.fold<double>(
    0.0,
    (sum, workout) =>
        sum + (workout.plannedEffectiveVolume(bodyWeightKg: bodyWeightKg) ?? 0.0),
  );
}

/// 1種目の予定ボリュームと実績ボリュームの差（実績 − 予定）を返す純粋関数。
///
/// - 予定を持たない直接実績記録: null
/// - 未実施の予定: 0 − 予定ボリューム（負の値）
/// - 予定から完了した実績: 実績ボリューム − 予定ボリューム
double? calculateWorkoutVolumeGap(
  Workout workout, {
  double bodyWeightKg = defaultAssumedBodyWeightKg,
}) {
  return workout.effectiveVolumeGap(bodyWeightKg: bodyWeightKg);
}

/// 達成率（実績ボリューム合計 ÷ 予定ボリューム合計）を返す純粋関数。
///
/// 予定ボリューム合計が 0 以下の場合はゼロ除算を避けて null を返す。
/// 予定を上回った場合は 1.0 を超える値（例: 1.15 = 115%）をそのまま返す。
double? calculateAchievementRate({
  required double actualVolume,
  required double plannedVolume,
}) {
  if (plannedVolume <= 0) {
    return null;
  }
  return actualVolume / plannedVolume;
}

/// 対象日のトレーニング一覧から予定／実績ボリューム・達成率・件数を集計する純粋関数。
DailyWorkoutProgress calculateDailyWorkoutProgress(
  List<Workout> workouts, {
  double bodyWeightKg = defaultAssumedBodyWeightKg,
}) {
  var plannedVolume = 0.0;
  var actualVolume = 0.0;
  var plannedCount = 0;
  var remainingPlannedCount = 0;
  var doneCount = 0;
  var doneSets = 0;
  var plannedTotalReps = 0;
  var actualTotalReps = 0;
  var hasBodyweight = false;
  var hasWeighted = false;
  var hasCardio = false;
  var plannedCardioMinutes = 0;
  var actualCardioMinutes = 0;
  var actualCardioDistanceKm = 0.0;
  var strengthPlannedCount = 0;
  var cardioPlannedCount = 0;

  for (final workout in workouts) {
    if (workout.isCardio) {
      hasCardio = true;
    } else if (workout.isBodyweight) {
      hasBodyweight = true;
    } else {
      hasWeighted = true;
    }
    if (workout.hasPlan) {
      plannedCount += 1;
      if (workout.isCardio) {
        cardioPlannedCount += 1;
        plannedCardioMinutes += workout.plannedDuration ?? 0;
      } else {
        strengthPlannedCount += 1;
        plannedVolume +=
            workout.plannedEffectiveVolume(bodyWeightKg: bodyWeightKg) ?? 0.0;
        plannedTotalReps += workout.plannedTotalReps ?? 0;
      }
    }
    if (workout.isPlanned) {
      remainingPlannedCount += 1;
    } else {
      doneCount += 1;
      if (workout.isCardio) {
        actualCardioMinutes += workout.effectiveDurationMinutes;
        if (workout.distanceKm != null && workout.distanceKm! > 0) {
          actualCardioDistanceKm += workout.distanceKm!;
        }
      } else {
        doneSets += workout.sets;
        actualVolume += workout.effectiveVolume(bodyWeightKg: bodyWeightKg);
        actualTotalReps += workout.totalReps;
      }
    }
  }

  return DailyWorkoutProgress(
    plannedVolume: plannedVolume,
    actualVolume: actualVolume,
    plannedCount: plannedCount,
    remainingPlannedCount: remainingPlannedCount,
    doneCount: doneCount,
    doneSets: doneSets,
    plannedTotalReps: plannedTotalReps,
    actualTotalReps: actualTotalReps,
    hasBodyweight: hasBodyweight,
    isBodyweightOnly: hasBodyweight && !hasWeighted && !hasCardio,
    plannedCardioMinutes: plannedCardioMinutes,
    actualCardioMinutes: actualCardioMinutes,
    actualCardioDistanceKm: actualCardioDistanceKm,
    strengthPlannedCount: strengthPlannedCount,
    cardioPlannedCount: cardioPlannedCount,
    hasCardio: hasCardio,
    isCardioOnly: hasCardio && !hasBodyweight && !hasWeighted,
  );
}

/// 前回記録と比較した成長バッジ文言を返す純粋関数（該当なしなら null）。
///
/// 有酸素種目では距離UP・時間UPを比較し、
/// 自重種目では重量が 0kg 同士でも合計回数（回数×セット）や推定負荷ボリュームで比較する。
String? describeWorkoutProgress(
  Workout previous,
  Workout current, {
  double bodyWeightKg = defaultAssumedBodyWeightKg,
}) {
  if (current.isCardio != previous.isCardio) {
    return null;
  }
  if (current.isCardio) {
    if (current.distanceKm != null &&
        previous.distanceKm != null &&
        current.distanceKm! > previous.distanceKm!) {
      return '🏃 距離UP';
    }
    if (current.effectiveDurationMinutes > previous.effectiveDurationMinutes) {
      return '⏱️ 時間UP';
    }
    return null;
  }
  if (current.weight > previous.weight) {
    return current.isBodyweight ? '🔥 加重UP' : '🔥 重量UP';
  }
  if (current.isBodyweight && current.totalReps > previous.totalReps) {
    return '📈 合計回数UP';
  }
  if (current.reps > previous.reps) {
    return '📈 回数UP';
  }
  if (current.effectiveVolume(bodyWeightKg: bodyWeightKg) >
      previous.effectiveVolume(bodyWeightKg: bodyWeightKg)) {
    return '📈 ボリュームUP';
  }
  return null;
}

/// 有酸素運動の時間・距離表記を整形する純粋関数（例: 「30分 / 5km」「20分」）。
String formatCardioSpec({
  required int durationMinutes,
  double? distanceKm,
}) {
  if (distanceKm != null && distanceKm > 0) {
    return '$durationMinutes分 / ${formatWorkoutNumber(distanceKm)}km';
  }
  return '$durationMinutes分';
}

/// 種目の負荷・回数・セット（または有酸素の時間・距離）表記を整形する純粋関数。
///
/// 有酸素種目は「30分 / 5km」または「30分」、
/// 自重種目は「自重 × 10回 × 3セット」（加重時は「自重+5kg × 10回 × 3セット」）、
/// 通常種目は「60kg × 8回 × 3セット」と表示する。
String formatWorkoutSpec({
  required double weight,
  required int reps,
  required int sets,
  bool isBodyweight = false,
  bool isCardio = false,
  int? durationMinutes,
  double? distanceKm,
}) {
  if (isCardio) {
    return formatCardioSpec(
      durationMinutes: durationMinutes ?? 0,
      distanceKm: distanceKm,
    );
  }
  if (isBodyweight) {
    final loadText = weight > 0 ? '自重+${formatWorkoutNumber(weight)}kg' : '自重';
    return '$loadText × $reps回 × $setsセット';
  }
  return '${formatWorkoutNumber(weight)}kg × $reps回 × $setsセット';
}

/// 履歴から指定種目の最新「実績」記録を返す純粋関数。
///
/// 同じ種目名の実績が複数ある場合は日時が新しいものを優先し、
/// 同一日時の場合はリスト後方（後から追加された記録）を優先する。
/// 予定（planned）の記録は「前回実績」には含めない。
/// 編集中の記録自身を除外したい場合は [exclude] を指定する。
Workout? findLatestWorkoutByExercise(
  List<Workout> workouts,
  String exerciseName, {
  Workout? exclude,
}) {
  final targetName = exerciseName.trim();
  if (targetName.isEmpty || workouts.isEmpty) {
    return null;
  }

  Workout? latest;
  var latestIndex = -1;

  for (var i = 0; i < workouts.length; i++) {
    final candidate = workouts[i];
    if (!candidate.isDone) {
      continue;
    }
    if (identical(candidate, exclude)) {
      continue;
    }
    if (candidate.exerciseName.trim() != targetName) {
      continue;
    }

    if (latest == null) {
      latest = candidate;
      latestIndex = i;
      continue;
    }

    final dateCompare = candidate.date.compareTo(latest.date);
    if (dateCompare > 0 || (dateCompare == 0 && i > latestIndex)) {
      latest = candidate;
      latestIndex = i;
    }
  }

  return latest;
}

/// ある記録 [target] に対して、それより前の同種目の最新「実績」記録を返す純粋関数。
///
/// 一覧カードで「前回より重量UP！」などの比較表示を行うために使用する。
/// [targetIndex] を渡した場合、同一日時の記録はより前のインデックスのみを対象とする。
Workout? findPreviousWorkoutFor(
  List<Workout> allWorkouts,
  Workout target, {
  int? targetIndex,
}) {
  final targetName = target.exerciseName.trim();
  if (targetName.isEmpty || allWorkouts.isEmpty) {
    return null;
  }

  Workout? previous;
  var previousIndex = -1;

  for (var i = 0; i < allWorkouts.length; i++) {
    final candidate = allWorkouts[i];
    if (!candidate.isDone) {
      continue;
    }
    if (targetIndex != null && i == targetIndex) {
      continue;
    }
    if (identical(candidate, target)) {
      continue;
    }
    if (candidate.exerciseName.trim() != targetName) {
      continue;
    }

    final vsTarget = candidate.date.compareTo(target.date);
    // 対象より未来の日時は「前回」ではない
    if (vsTarget > 0) {
      continue;
    }
    // 同一日時の場合はリスト上で前にある記録だけを前回とみなす
    if (vsTarget == 0 && (targetIndex == null || i >= targetIndex)) {
      continue;
    }

    if (previous == null) {
      previous = candidate;
      previousIndex = i;
      continue;
    }

    final vsPrevious = candidate.date.compareTo(previous.date);
    if (vsPrevious > 0 || (vsPrevious == 0 && i > previousIndex)) {
      previous = candidate;
      previousIndex = i;
    }
  }

  return previous;
}

/// 直近の実績記録から種目名で重複を除いた最新記録一覧を最大 [limit] 件返す純粋関数。
///
/// 記録日時が新しいものを優先し、同一日時の場合はリスト後方（後から追加された記録）を優先する。
List<Workout> extractRecentUniqueWorkouts(
  List<Workout> workouts, {
  int limit = 8,
}) {
  if (workouts.isEmpty || limit <= 0) {
    return [];
  }

  final indexed = workouts
      .asMap()
      .entries
      .where((entry) => entry.value.isDone)
      .toList()
    ..sort((a, b) {
      final dateCompare = b.value.date.compareTo(a.value.date);
      if (dateCompare != 0) {
        return dateCompare;
      }
      return b.key.compareTo(a.key);
    });

  final seenNames = <String>{};
  final result = <Workout>[];

  for (final entry in indexed) {
    final key = entry.value.exerciseName.trim();
    if (key.isEmpty || seenNames.contains(key)) {
      continue;
    }
    seenNames.add(key);
    result.add(entry.value);
    if (result.length >= limit) {
      break;
    }
  }

  return result;
}

/// 重量・ボリュームの数値を整数なら小数なし、端数があれば小数1桁で整形する。
String formatWorkoutNumber(double value) {
  return value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1);
}

/// ボリューム差などの符号付き数値を整形する（例: +150 / -360 / ±0）。
String formatSignedWorkoutNumber(double value) {
  if (value.abs() < 1e-9) {
    return '±0';
  }
  final sign = value > 0 ? '+' : '-';
  return '$sign${formatWorkoutNumber(value.abs())}';
}

/// 回数差などの符号付き整数を整形する（例: +6 / -4 / ±0）。
String formatSignedWorkoutInt(int value) {
  if (value == 0) {
    return '±0';
  }
  return value > 0 ? '+$value' : '$value';
}

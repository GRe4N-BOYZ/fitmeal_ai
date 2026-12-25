import 'meal.dart';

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

  final double weight;
  final int reps;
  final int sets;
  final int rir;
  final DateTime date;

  /// 記録の状態（既存データ互換のためデフォルトは実績）。
  final WorkoutStatus status;

  /// 予定から実績へ切り替えた際に元の予定値を保持するためのフィールド。
  /// 予定なし（直接実績登録・旧データ）の場合は null。
  final double? plannedWeight;
  final int? plannedReps;
  final int? plannedSets;
  final int? plannedRir;

  const Workout({
    required this.exerciseName,
    required this.weight,
    required this.reps,
    required this.sets,
    required this.rir,
    required this.date,
    this.status = WorkoutStatus.done,
    this.plannedWeight,
    this.plannedReps,
    this.plannedSets,
    this.plannedRir,
  });

  /// 予定状態かどうか。
  bool get isPlanned => status == WorkoutStatus.planned;

  /// 実績状態かどうか。
  bool get isDone => status == WorkoutStatus.done;

  /// 予定情報を持つかどうか（予定のまま、または予定から実績へ完了した記録）。
  bool get hasPlan =>
      isPlanned ||
      (plannedWeight != null && plannedReps != null && plannedSets != null);

  /// この種目の現在値に基づくボリューム（重量 × 回数 × セット数）。
  double get volume => weight * reps * sets;

  /// 予定ボリューム（kg）。予定を持たない直接実績記録では null。
  double? get plannedVolume {
    if (isPlanned) {
      return volume;
    }
    if (plannedWeight != null && plannedReps != null && plannedSets != null) {
      return plannedWeight! * plannedReps! * plannedSets!;
    }
    return null;
  }

  /// 実績ボリューム（kg）。予定のまま未実施の種目は 0。
  double get actualVolume => isDone ? volume : 0.0;

  /// 種目ごとの予定ボリュームと実績ボリュームの差（実績 − 予定）。
  /// 予定を持たない直接実績記録では null。
  double? get volumeGap => calculateWorkoutVolumeGap(this);

  /// 予定として登録された種目を実績へ切り替えた新しい [Workout] を返す。
  /// 切り替え前の予定値を [plannedWeight] 等へ保存し、ギャップ比較に使えるようにする。
  Workout completeAsActual({
    required double weight,
    required int reps,
    required int sets,
    required int rir,
    DateTime? date,
  }) {
    final keepPlan = hasPlan;
    return Workout(
      exerciseName: exerciseName,
      weight: weight,
      reps: reps,
      sets: sets,
      rir: rir,
      date: date ?? this.date,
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
    WorkoutStatus? status,
    double? plannedWeight,
    int? plannedReps,
    int? plannedSets,
    int? plannedRir,
  }) {
    return Workout(
      exerciseName: exerciseName ?? this.exerciseName,
      weight: weight ?? this.weight,
      reps: reps ?? this.reps,
      sets: sets ?? this.sets,
      rir: rir ?? this.rir,
      date: date ?? this.date,
      status: status ?? this.status,
      plannedWeight: plannedWeight ?? this.plannedWeight,
      plannedReps: plannedReps ?? this.plannedReps,
      plannedSets: plannedSets ?? this.plannedSets,
      plannedRir: plannedRir ?? this.plannedRir,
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

    // 既存データ形式との完全な互換性を保つため、通常の実績記録（予定なし）では
    // 従来どおり6キーのみを出力し、予定または予定由来の実績のみ追加キーを書き出す。
    final hasPlanMetadata =
        plannedWeight != null ||
        plannedReps != null ||
        plannedSets != null ||
        plannedRir != null;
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
    }

    return map;
  }

  factory Workout.fromMap(Map<String, dynamic> map) {
    return Workout(
      exerciseName: map['exerciseName'] as String,
      weight: (map['weight'] as num).toDouble(),
      reps: map['reps'] as int,
      sets: map['sets'] as int,
      rir: map['rir'] as int,
      date: DateTime.parse(map['date'] as String),
      status: WorkoutStatus.fromName(map['status'] as String?),
      plannedWeight: (map['plannedWeight'] as num?)?.toDouble(),
      plannedReps: map['plannedReps'] as int?,
      plannedSets: map['plannedSets'] as int?,
      plannedRir: map['plannedRir'] as int?,
    );
  }
}

/// 1日分の予定・実績ボリュームと達成率・ギャップを集計した値オブジェクト。
class DailyWorkoutProgress {
  /// 予定ボリューム合計（kg）。未実施の予定 + 予定から実績化した種目の元予定の合算。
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

  const DailyWorkoutProgress({
    required this.plannedVolume,
    required this.actualVolume,
    required this.plannedCount,
    required this.remainingPlannedCount,
    required this.doneCount,
    required this.doneSets,
  });

  /// 当日に予定が1件以上存在するか。
  bool get hasPlan => plannedCount > 0;

  /// 当日のボリューム差（実績合計 − 予定合計）。予定ボリュームが0以下なら null。
  double? get volumeGap =>
      plannedVolume > 0 ? actualVolume - plannedVolume : null;

  /// 当日の達成率（実績ボリューム合計 ÷ 予定ボリューム合計）。予定ボリュームが0以下なら null。
  double? get achievementRate => calculateAchievementRate(
    actualVolume: actualVolume,
    plannedVolume: plannedVolume,
  );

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
double calculateTotalVolume(List<Workout> workouts) {
  return calculateActualVolume(workouts);
}

/// 実績（done）の総ボリューム合計（kg）を返す純粋関数。
double calculateActualVolume(List<Workout> workouts) {
  return workouts
      .where((workout) => workout.isDone)
      .fold<double>(0.0, (sum, workout) => sum + workout.volume);
}

/// 予定ボリューム合計（kg）を返す純粋関数。
/// 未実施の予定と、予定から実績へ完了した種目の元予定ボリュームを合算する。
double calculatePlannedVolume(List<Workout> workouts) {
  return workouts.fold<double>(
    0.0,
    (sum, workout) => sum + (workout.plannedVolume ?? 0.0),
  );
}

/// 1種目の予定ボリュームと実績ボリュームの差（実績 − 予定）を返す純粋関数。
///
/// - 予定を持たない直接実績記録: null
/// - 未実施の予定: 0 − 予定ボリューム（負の値）
/// - 予定から完了した実績: 実績ボリューム − 予定ボリューム
double? calculateWorkoutVolumeGap(Workout workout) {
  final target = workout.plannedVolume;
  if (target == null) {
    return null;
  }
  return workout.actualVolume - target;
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
DailyWorkoutProgress calculateDailyWorkoutProgress(List<Workout> workouts) {
  var plannedVolume = 0.0;
  var actualVolume = 0.0;
  var plannedCount = 0;
  var remainingPlannedCount = 0;
  var doneCount = 0;
  var doneSets = 0;

  for (final workout in workouts) {
    if (workout.hasPlan) {
      plannedCount += 1;
      plannedVolume += workout.plannedVolume ?? 0.0;
    }
    if (workout.isPlanned) {
      remainingPlannedCount += 1;
    } else {
      doneCount += 1;
      doneSets += workout.sets;
      actualVolume += workout.volume;
    }
  }

  return DailyWorkoutProgress(
    plannedVolume: plannedVolume,
    actualVolume: actualVolume,
    plannedCount: plannedCount,
    remainingPlannedCount: remainingPlannedCount,
    doneCount: doneCount,
    doneSets: doneSets,
  );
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

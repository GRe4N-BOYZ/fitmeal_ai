import 'meal.dart';

class Workout {
  final String exerciseName;

  final double weight;
  final int reps;
  final int sets;
  final int rir;
  final DateTime date;

  const Workout({
    required this.exerciseName,
    required this.weight,
    required this.reps,
    required this.sets,
    required this.rir,
    required this.date,
  });

  /// この種目の総ボリューム（重量 × 回数 × セット数）。
  double get volume => weight * reps * sets;

  Workout copyWith({
    String? exerciseName,
    double? weight,
    int? reps,
    int? sets,
    int? rir,
    DateTime? date,
  }) {
    return Workout(
      exerciseName: exerciseName ?? this.exerciseName,
      weight: weight ?? this.weight,
      reps: reps ?? this.reps,
      sets: sets ?? this.sets,
      rir: rir ?? this.rir,
      date: date ?? this.date,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'exerciseName': exerciseName,
      'weight': weight,
      'reps': reps,
      'sets': sets,
      'rir': rir,
      'date': date.toIso8601String(),
    };
  }

  factory Workout.fromMap(Map<String, dynamic> map) {
    return Workout(
      exerciseName: map['exerciseName'] as String,
      weight: (map['weight'] as num).toDouble(),
      reps: map['reps'] as int,
      sets: map['sets'] as int,
      rir: map['rir'] as int,
      date: DateTime.parse(map['date'] as String),
    );
  }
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

/// 複数のトレーニング記録の総ボリューム合計（kg）を返す純粋関数。
double calculateTotalVolume(List<Workout> workouts) {
  return workouts.fold<double>(0.0, (sum, workout) => sum + workout.volume);
}

/// 履歴から指定種目の最新記録を返す純粋関数。
///
/// 同じ種目名の記録が複数ある場合は日時が新しいものを優先し、
/// 同一日時の場合はリスト後方（後から追加された記録）を優先する。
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

/// ある記録 [target] に対して、それより前の同種目の最新記録を返す純粋関数。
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

/// 直近の記録から種目名で重複を除いた最新記録一覧を最大 [limit] 件返す純粋関数。
///
/// 記録日時が新しいものを優先し、同一日時の場合はリスト後方（後から追加された記録）を優先する。
List<Workout> extractRecentUniqueWorkouts(
  List<Workout> workouts, {
  int limit = 8,
}) {
  if (workouts.isEmpty || limit <= 0) {
    return [];
  }

  final indexed = workouts.asMap().entries.toList()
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

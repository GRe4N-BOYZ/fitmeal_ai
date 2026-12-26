import 'workout_preset.dart';

class WorkoutMenuExercise {
  final String exerciseName;
  final double weight;
  final int reps;
  final int sets;
  final int rir;

  /// 自重種目かどうか（既存データ互換のためデフォルトは false）。
  final bool isBodyweight;

  /// 有酸素種目かどうか（既存データ互換のためデフォルトは false）。
  final bool isCardio;

  /// 有酸素種目の目標時間（分）。筋トレ種目では null。
  final int? durationMinutes;

  /// 有酸素種目の目標距離（km、任意）。未設定または筋トレ種目では null。
  final double? distanceKm;

  const WorkoutMenuExercise({
    required this.exerciseName,
    this.weight = 0.0,
    this.reps = 0,
    this.sets = 0,
    this.rir = 0,
    this.isBodyweight = false,
    this.isCardio = false,
    this.durationMinutes,
    this.distanceKm,
  });

  Map<String, dynamic> toMap() {
    return {
      'exerciseName': exerciseName,
      'weight': weight,
      'reps': reps,
      'sets': sets,
      'rir': rir,
      if (isCardio) 'isCardio': true,
      if (isCardio && durationMinutes != null)
        'durationMinutes': durationMinutes,
      if (isCardio && distanceKm != null) 'distanceKm': distanceKm,
      if (!isCardio && isBodyweight) 'isBodyweight': true,
    };
  }

  factory WorkoutMenuExercise.fromMap(
    Map<String, dynamic> map,
  ) {
    final exerciseName = map['exerciseName'] as String;
    final isCardio = map['isCardio'] == true;
    final weight = (map['weight'] as num?)?.toDouble() ?? 0.0;
    final isBodyweight = isCardio
        ? false
        : (map.containsKey('isBodyweight')
              ? map['isBodyweight'] == true
              : (weight == 0 && inferIsBodyweightExercise(exerciseName)));

    return WorkoutMenuExercise(
      exerciseName: exerciseName,
      weight: weight,
      reps: (map['reps'] as num?)?.toInt() ?? 0,
      sets: (map['sets'] as num?)?.toInt() ?? 0,
      rir: (map['rir'] as num?)?.toInt() ?? 0,
      isBodyweight: isBodyweight,
      isCardio: isCardio,
      durationMinutes: (map['durationMinutes'] as num?)?.toInt(),
      distanceKm: (map['distanceKm'] as num?)?.toDouble(),
    );
  }
}
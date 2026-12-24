/// キャラの成長タイプ。パラメータ（筋肉・スタミナ・バランス）の最大値から決まる。
enum GrowthType {
  muscle('筋肉型'),
  stamina('スタミナ型'),
  balance('バランス型');

  final String label;

  const GrowthType(this.label);
}

/// 育成キャラの状態モデル。
///
/// 食事記録の継続に応じてレベル・経験値・3パラメータ・連続記録日数が更新される。
class PetState {
  /// パラメータの初期値かつ衰退時の下限値（ゼロ以下にしないための基準）。
  static const double initialParameter = 1.0;

  /// 浮動小数点の丸め誤差で「同点」を取りこぼさないための比較許容誤差。
  static const double _tieTolerance = 1e-9;

  final int level;

  /// 現レベル内の累計経験値。
  final int exp;

  final double muscle;
  final double stamina;
  final double balance;

  /// 連続記録日数。
  final int streakDays;

  /// 最後に食事を記録した日（未記録なら null）。
  final DateTime? lastRecordDate;

  const PetState({
    this.level = 1,
    this.exp = 0,
    this.muscle = initialParameter,
    this.stamina = initialParameter,
    this.balance = initialParameter,
    this.streakDays = 0,
    this.lastRecordDate,
  });

  /// 3パラメータの最大値から成長タイプを導出する。
  /// 同点の場合はバランス型を優先する。
  GrowthType get growthType {
    if (muscle > stamina + _tieTolerance && muscle > balance + _tieTolerance) {
      return GrowthType.muscle;
    }
    if (stamina > muscle + _tieTolerance && stamina > balance + _tieTolerance) {
      return GrowthType.stamina;
    }
    return GrowthType.balance;
  }

  PetState copyWith({
    int? level,
    int? exp,
    double? muscle,
    double? stamina,
    double? balance,
    int? streakDays,
    DateTime? lastRecordDate,
  }) {
    return PetState(
      level: level ?? this.level,
      exp: exp ?? this.exp,
      muscle: muscle ?? this.muscle,
      stamina: stamina ?? this.stamina,
      balance: balance ?? this.balance,
      streakDays: streakDays ?? this.streakDays,
      lastRecordDate: lastRecordDate ?? this.lastRecordDate,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'level': level,
      'exp': exp,
      'muscle': muscle,
      'stamina': stamina,
      'balance': balance,
      'streakDays': streakDays,
      'lastRecordDate': lastRecordDate?.toIso8601String(),
    };
  }

  factory PetState.fromMap(Map<String, dynamic> map) {
    final rawDate = map['lastRecordDate'] as String?;
    final parsedDate = rawDate != null ? DateTime.tryParse(rawDate) : null;

    return PetState(
      level: (map['level'] as num?)?.toInt() ?? 1,
      exp: (map['exp'] as num?)?.toInt() ?? 0,
      muscle: (map['muscle'] as num?)?.toDouble() ?? initialParameter,
      stamina: (map['stamina'] as num?)?.toDouble() ?? initialParameter,
      balance: (map['balance'] as num?)?.toDouble() ?? initialParameter,
      streakDays: (map['streakDays'] as num?)?.toInt() ?? 0,
      lastRecordDate: parsedDate,
    );
  }
}

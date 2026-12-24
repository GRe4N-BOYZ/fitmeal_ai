/// 体重データの出典（手入力 / ヘルスコネクト自動同期）。
enum WeightSource {
  manual('手入力'),
  healthConnect('自動');

  /// ホーム画面の体重カード等に表示する日本語ラベル。
  final String label;

  const WeightSource(this.label);
}

/// 体重・体脂肪率の1回分の記録モデル。
///
/// 手入力（SharedPreferences 保存）とヘルスコネクト自動同期の両方を
/// 同じ形式で扱うことで、新しい方の選択や前回比の計算を単純化する。
class WeightRecord {
  /// 体重（kg）
  final double weightKg;

  /// 体脂肪率（%、任意）
  final double? bodyFatPercent;

  /// 計測・記録日時
  final DateTime recordedAt;

  /// 取得元（手入力 / 自動）
  final WeightSource source;

  const WeightRecord({
    required this.weightKg,
    this.bodyFatPercent,
    required this.recordedAt,
    required this.source,
  });

  WeightRecord copyWith({
    double? weightKg,
    double? bodyFatPercent,
    DateTime? recordedAt,
    WeightSource? source,
  }) {
    return WeightRecord(
      weightKg: weightKg ?? this.weightKg,
      bodyFatPercent: bodyFatPercent ?? this.bodyFatPercent,
      recordedAt: recordedAt ?? this.recordedAt,
      source: source ?? this.source,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'weightKg': weightKg,
      'bodyFatPercent': bodyFatPercent,
      'recordedAt': recordedAt.toIso8601String(),
      'source': source.name,
    };
  }

  factory WeightRecord.fromMap(Map<String, dynamic> map) {
    final rawDate = map['recordedAt'] as String?;
    final parsedDate = rawDate != null ? DateTime.tryParse(rawDate) : null;
    final rawSource = map['source'] as String?;
    final resolvedSource = WeightSource.values.firstWhere(
      (value) => value.name == rawSource || value.label == rawSource,
      orElse: () => WeightSource.manual,
    );

    return WeightRecord(
      weightKg: (map['weightKg'] as num).toDouble(),
      bodyFatPercent: (map['bodyFatPercent'] as num?)?.toDouble(),
      recordedAt: parsedDate ?? DateTime.now(),
      source: resolvedSource,
    );
  }
}

/// ホーム画面の体重カードに表示するための集約データ。
class WeightSummary {
  /// 自動同期と手入力のうち最新のレコード。
  final WeightRecord latest;

  /// 前回のレコードとの体重差（kg）。前回記録がない場合は null。
  final double? diffFromPreviousKg;

  const WeightSummary({
    required this.latest,
    this.diffFromPreviousKg,
  });
}

/// 手入力の履歴とヘルスコネクト由来の記録を統合し、
/// 「自動同期と手入力のうち新しい方」と「前回比」を算出する純粋関数。
///
/// 記録が1件もない場合は null を返す。
WeightSummary? resolveWeightSummary({
  required List<WeightRecord> manualRecords,
  List<WeightRecord> healthRecords = const [],
}) {
  final combined = <WeightRecord>[...manualRecords, ...healthRecords];
  if (combined.isEmpty) {
    return null;
  }

  // 記録日時の新しい順に並べる。
  // 完全に同時刻だった場合は、ユーザーが明示的に入力した手入力を優先する。
  combined.sort((a, b) {
    final dateCompare = b.recordedAt.compareTo(a.recordedAt);
    if (dateCompare != 0) {
      return dateCompare;
    }
    if (a.source == b.source) {
      return 0;
    }
    return a.source == WeightSource.manual ? -1 : 1;
  });

  final latest = combined.first;
  final previous = combined.length >= 2 ? combined[1] : null;
  final diff = previous != null ? latest.weightKg - previous.weightKg : null;

  return WeightSummary(
    latest: latest,
    diffFromPreviousKg: diff,
  );
}

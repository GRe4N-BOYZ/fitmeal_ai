import '../services/search_normalizer.dart';

/// 体重記録が未登録のときに消費カロリー・自重負荷の推定へ仮定する標準体重（kg）。
const double defaultAssumedBodyWeightKg = 65.0;

/// プリセット外の自重種目に適用する推定負荷係数（体重に対する割合）。
/// 例: 体重65kg × 0.50 = 32.5kg相当。
const double defaultBodyweightFactor = 0.50;

/// プリセット外の筋トレ種目に適用する標準 METs 目安（中強度の筋力トレーニング）。
const double defaultWorkoutMets = 5.0;

/// プリセット外の有酸素種目に適用する標準 METs 目安（中強度の有酸素運動）。
const double defaultCardioMets = 5.0;

/// 有酸素種目を新規選択したときのデフォルト時間目安（分）。
const int defaultCardioDurationMinutes = 30;

/// 種目の対象部位・カテゴリ（プリセット分類用）。
enum ExerciseBodyPart {
  chest('胸'),
  back('背中'),
  legs('脚'),
  shoulders('肩'),
  arms('腕'),
  abs('腹筋'),
  cardio('有酸素');

  final String label;

  const ExerciseBodyPart(this.label);
}

/// 定番のトレーニング種目プリセット（筋トレ・自重・有酸素）。
///
/// 検索や部位別チップからの候補提示に加え、自重種目フラグ・有酸素フラグ・
/// 自重推定負荷係数・消費カロリー推定用の METs / インターバル目安を保持する。
class ExercisePreset {
  final String name;
  final ExerciseBodyPart bodyPart;

  /// ひらがな・別名などの検索用キーワード。
  final List<String> keywords;

  /// 自重トレーニングかどうか（重量入力の任意化・推定負荷計算に使用）。
  final bool isBodyweight;

  /// 有酸素運動かどうか（時間・任意距離入力とスタミナ育成寄与に使用）。
  final bool isCardio;

  /// 自重種目における体重に対する推定負荷係数（例: 腕立て伏せ=0.65、懸垂=1.0）。
  /// 非自重種目では 0.0。
  final double bodyweightFactor;

  /// 消費カロリー推定に使う METs 目安（Compendium of Physical Activities 準拠の目安値）。
  final double mets;

  /// 1回（1レップ）あたりの動作時間目安（秒）。有酸素種目では未使用。
  final double secondsPerRep;

  /// セット間の休憩時間目安（秒）。有酸素種目では未使用。
  final int restSecondsPerSet;

  const ExercisePreset({
    required this.name,
    required this.bodyPart,
    this.keywords = const [],
    this.isBodyweight = false,
    this.isCardio = false,
    this.bodyweightFactor = 0.0,
    this.mets = defaultWorkoutMets,
    this.secondsPerRep = 3.0,
    this.restSecondsPerSet = 60,
  });
}

/// 部位・カテゴリ別の定番種目リスト（筋トレ・自重・有酸素）。
const List<ExercisePreset> workoutExercisePresets = [
  // 胸
  ExercisePreset(
    name: 'ベンチプレス',
    bodyPart: ExerciseBodyPart.chest,
    keywords: ['べんちぷれす', 'bench'],
    mets: 6.0,
    restSecondsPerSet: 90,
  ),
  ExercisePreset(
    name: 'インクラインダンベルプレス',
    bodyPart: ExerciseBodyPart.chest,
    keywords: ['いんくらいん', 'だんべるぷれす'],
    mets: 5.5,
    restSecondsPerSet: 75,
  ),
  ExercisePreset(
    name: 'ダンベルフライ',
    bodyPart: ExerciseBodyPart.chest,
    keywords: ['だんべるふらい', 'ふらい'],
    mets: 4.0,
    restSecondsPerSet: 60,
  ),
  ExercisePreset(
    name: '腕立て伏せ',
    bodyPart: ExerciseBodyPart.chest,
    keywords: ['うでたてふせ', 'うでたて', 'プッシュアップ', 'ぷっしゅあっぷ'],
    isBodyweight: true,
    bodyweightFactor: 0.65,
    mets: 5.0,
    restSecondsPerSet: 60,
  ),
  ExercisePreset(
    name: '膝つき腕立て伏せ',
    bodyPart: ExerciseBodyPart.chest,
    keywords: ['ひざつきうでたて', '膝立て伏せ', 'ニーリングプッシュアップ', 'うでたて'],
    isBodyweight: true,
    bodyweightFactor: 0.45,
    mets: 3.8,
    restSecondsPerSet: 60,
  ),

  // 背中
  ExercisePreset(
    name: 'デッドリフト',
    bodyPart: ExerciseBodyPart.back,
    keywords: ['でっどりふと', 'deadlift'],
    mets: 6.0,
    restSecondsPerSet: 90,
  ),
  ExercisePreset(
    name: '懸垂',
    bodyPart: ExerciseBodyPart.back,
    keywords: ['けんすい', 'チンニング', 'ちんにんぐ', 'プルアップ'],
    isBodyweight: true,
    bodyweightFactor: 1.0,
    mets: 6.0,
    restSecondsPerSet: 75,
  ),
  ExercisePreset(
    name: '斜め懸垂',
    bodyPart: ExerciseBodyPart.back,
    keywords: ['ななめけんすい', 'インバーテッドロウ', '自重ロウ'],
    isBodyweight: true,
    bodyweightFactor: 0.60,
    mets: 4.5,
    restSecondsPerSet: 60,
  ),
  ExercisePreset(
    name: '背筋',
    bodyPart: ExerciseBodyPart.back,
    keywords: ['はいきん', 'バックエクステンション', 'スーパーマン', '自重背筋'],
    isBodyweight: true,
    bodyweightFactor: 0.35,
    mets: 3.8,
    restSecondsPerSet: 45,
  ),
  ExercisePreset(
    name: 'ラットプルダウン',
    bodyPart: ExerciseBodyPart.back,
    keywords: ['らっとぷるだうん', 'らっと'],
    mets: 5.0,
    restSecondsPerSet: 60,
  ),
  ExercisePreset(
    name: 'ベントオーバーロウ',
    bodyPart: ExerciseBodyPart.back,
    keywords: ['べんとおーばーろう', 'ローイング', 'ろういんぐ'],
    mets: 5.5,
    restSecondsPerSet: 75,
  ),

  // 脚
  ExercisePreset(
    name: 'スクワット',
    bodyPart: ExerciseBodyPart.legs,
    keywords: ['すくわっと', 'squat'],
    mets: 6.0,
    restSecondsPerSet: 90,
  ),
  ExercisePreset(
    name: 'スクワット（自重）',
    bodyPart: ExerciseBodyPart.legs,
    keywords: ['じじゅうすくわっと', '自重スクワット', 'エアスクワット', 'すくわっと'],
    isBodyweight: true,
    bodyweightFactor: 0.65,
    mets: 5.0,
    restSecondsPerSet: 60,
  ),
  ExercisePreset(
    name: 'ランジ（自重）',
    bodyPart: ExerciseBodyPart.legs,
    keywords: ['らんじ', 'lunge', '自重ランジ'],
    isBodyweight: true,
    bodyweightFactor: 0.55,
    mets: 5.0,
    restSecondsPerSet: 60,
  ),
  ExercisePreset(
    name: 'ヒップリフト',
    bodyPart: ExerciseBodyPart.legs,
    keywords: ['ひっぷりふと', 'グルートブリッジ', 'お尻', '自重お尻'],
    isBodyweight: true,
    bodyweightFactor: 0.45,
    mets: 3.8,
    restSecondsPerSet: 45,
  ),
  ExercisePreset(
    name: 'カーフレイズ（自重）',
    bodyPart: ExerciseBodyPart.legs,
    keywords: ['かーふれいず', 'ふくらはぎ', 'かかあげ', '踵上げ'],
    isBodyweight: true,
    bodyweightFactor: 0.50,
    mets: 3.5,
    restSecondsPerSet: 45,
  ),
  ExercisePreset(
    name: 'レッグプレス',
    bodyPart: ExerciseBodyPart.legs,
    keywords: ['れっぐぷれす'],
    mets: 5.5,
    restSecondsPerSet: 75,
  ),
  ExercisePreset(
    name: 'ブルガリアンスクワット',
    bodyPart: ExerciseBodyPart.legs,
    keywords: ['ぶるがりあんすくわっと', 'ぶるがりあん'],
    mets: 5.5,
    restSecondsPerSet: 75,
  ),
  ExercisePreset(
    name: 'ルーマニアンデッドリフト',
    bodyPart: ExerciseBodyPart.legs,
    keywords: ['るーまにあんでっどりふと', 'rdl'],
    mets: 5.5,
    restSecondsPerSet: 75,
  ),

  // 肩
  ExercisePreset(
    name: 'ショルダープレス',
    bodyPart: ExerciseBodyPart.shoulders,
    keywords: ['しょるだーぷれす', 'かた'],
    mets: 5.0,
    restSecondsPerSet: 75,
  ),
  ExercisePreset(
    name: 'サイドレイズ',
    bodyPart: ExerciseBodyPart.shoulders,
    keywords: ['さいどれいず'],
    mets: 3.8,
    restSecondsPerSet: 45,
  ),
  ExercisePreset(
    name: 'リアレイズ',
    bodyPart: ExerciseBodyPart.shoulders,
    keywords: ['りあれいず'],
    mets: 3.8,
    restSecondsPerSet: 45,
  ),
  ExercisePreset(
    name: 'パイクプッシュアップ',
    bodyPart: ExerciseBodyPart.shoulders,
    keywords: ['ぱいくぷっしゅあっぷ', '逆立ち腕立て', '自重肩'],
    isBodyweight: true,
    bodyweightFactor: 0.65,
    mets: 5.0,
    restSecondsPerSet: 60,
  ),

  // 腕
  ExercisePreset(
    name: 'アームカール',
    bodyPart: ExerciseBodyPart.arms,
    keywords: ['あーむかーる', 'ダンベルカール', 'だんべるかーる', '二頭筋'],
    mets: 3.8,
    restSecondsPerSet: 45,
  ),
  ExercisePreset(
    name: 'ハンマーカール',
    bodyPart: ExerciseBodyPart.arms,
    keywords: ['はんまーかーる'],
    mets: 3.8,
    restSecondsPerSet: 45,
  ),
  ExercisePreset(
    name: 'トライセプスエクステンション',
    bodyPart: ExerciseBodyPart.arms,
    keywords: ['とらいせぷす', '三頭筋'],
    mets: 3.8,
    restSecondsPerSet: 45,
  ),
  ExercisePreset(
    name: 'ディップス',
    bodyPart: ExerciseBodyPart.arms,
    keywords: ['でぃっぷす'],
    isBodyweight: true,
    bodyweightFactor: 0.85,
    mets: 6.0,
    restSecondsPerSet: 75,
  ),
  ExercisePreset(
    name: 'ベンチディップス',
    bodyPart: ExerciseBodyPart.arms,
    keywords: ['べんちでぃっぷす', 'リバースプッシュアップ', '二の腕'],
    isBodyweight: true,
    bodyweightFactor: 0.55,
    mets: 4.5,
    restSecondsPerSet: 60,
  ),

  // 腹筋
  ExercisePreset(
    name: 'クランチ',
    bodyPart: ExerciseBodyPart.abs,
    keywords: ['くらんち', 'ふっきん'],
    isBodyweight: true,
    bodyweightFactor: 0.35,
    mets: 4.0,
    restSecondsPerSet: 45,
  ),
  ExercisePreset(
    name: 'シットアップ',
    bodyPart: ExerciseBodyPart.abs,
    keywords: ['しっとあっぷ', '上体起こし', '腹筋', 'ふっきん'],
    isBodyweight: true,
    bodyweightFactor: 0.40,
    mets: 4.0,
    restSecondsPerSet: 45,
  ),
  ExercisePreset(
    name: 'バイシクルクランチ',
    bodyPart: ExerciseBodyPart.abs,
    keywords: ['ばいしくるくらんち', '腹斜筋', 'ひねり腹筋'],
    isBodyweight: true,
    bodyweightFactor: 0.40,
    mets: 4.5,
    restSecondsPerSet: 45,
  ),
  ExercisePreset(
    name: 'レッグレイズ',
    bodyPart: ExerciseBodyPart.abs,
    keywords: ['れっぐれいず', 'かふくぶ'],
    isBodyweight: true,
    bodyweightFactor: 0.40,
    mets: 4.0,
    restSecondsPerSet: 45,
  ),
  ExercisePreset(
    name: 'アブローラー',
    bodyPart: ExerciseBodyPart.abs,
    keywords: ['あぶろーらー', '腹筋ローラー', 'コロコロ'],
    isBodyweight: true,
    bodyweightFactor: 0.50,
    mets: 5.0,
    restSecondsPerSet: 60,
  ),
  ExercisePreset(
    name: 'プランク',
    bodyPart: ExerciseBodyPart.abs,
    keywords: ['ぷらんく', 'plank', '体幹'],
    isBodyweight: true,
    bodyweightFactor: 0.45,
    mets: 4.0,
    restSecondsPerSet: 45,
  ),
  ExercisePreset(
    name: 'マウンテンクライマー',
    bodyPart: ExerciseBodyPart.abs,
    keywords: ['まうんてんくらいまー', '体幹', '腹筋'],
    isBodyweight: true,
    bodyweightFactor: 0.50,
    mets: 6.5,
    restSecondsPerSet: 60,
  ),

  // 有酸素運動
  ExercisePreset(
    name: '散歩',
    bodyPart: ExerciseBodyPart.cardio,
    keywords: ['さんぽ', 'ぶらぶら', 'stroll', 'walk'],
    isCardio: true,
    mets: 3.0,
  ),
  ExercisePreset(
    name: 'ウォーキング',
    bodyPart: ExerciseBodyPart.cardio,
    keywords: ['うぉーきんぐ', 'うおーきんぐ', 'walking', '早歩き', 'はやあるき'],
    isCardio: true,
    mets: 3.8,
  ),
  ExercisePreset(
    name: 'ジョギング',
    bodyPart: ExerciseBodyPart.cardio,
    keywords: ['じょぎんぐ', 'jogging', 'jog'],
    isCardio: true,
    mets: 7.0,
  ),
  ExercisePreset(
    name: 'ランニング',
    bodyPart: ExerciseBodyPart.cardio,
    keywords: ['らんにんぐ', 'running', 'run', 'ラン'],
    isCardio: true,
    mets: 8.3,
  ),
  ExercisePreset(
    name: 'サイクリング',
    bodyPart: ExerciseBodyPart.cardio,
    keywords: ['さいくりんぐ', '自転車', 'じてんしゃ', 'cycling', 'bike'],
    isCardio: true,
    mets: 6.8,
  ),
  ExercisePreset(
    name: '水泳',
    bodyPart: ExerciseBodyPart.cardio,
    keywords: ['すいえい', 'スイミング', 'すいみんぐ', 'プール', 'swimming', 'swim'],
    isCardio: true,
    mets: 7.0,
  ),
  ExercisePreset(
    name: '縄跳び',
    bodyPart: ExerciseBodyPart.cardio,
    keywords: ['なわとび', 'ジャンプロープ', 'jump rope'],
    isCardio: true,
    mets: 10.0,
  ),
  ExercisePreset(
    name: 'エアロバイク',
    bodyPart: ExerciseBodyPart.cardio,
    keywords: ['えあろばいく', 'フィットネスバイク', 'スピンバイク', 'exercise bike'],
    isCardio: true,
    mets: 6.0,
  ),
];

/// 自重種目とみなす代表的なキーワード（自由入力・旧データの補完判定用）。
const List<String> _bodyweightKeywordHints = [
  '自重',
  'じじゅう',
  'アブローラー',
  '腹筋ローラー',
  '腕立て',
  'プッシュアップ',
  '懸垂',
  'チンニング',
  'ディップス',
  'クランチ',
  'レッグレイズ',
  'プランク',
  'バーピー',
  'シットアップ',
  'ヒップリフト',
  'グルートブリッジ',
  '背筋',
  'マウンテンクライマー',
];

/// 有酸素運動とみなす代表的なキーワード（自由入力の補完判定用）。
const List<String> _cardioKeywordHints = [
  '散歩',
  'さんぽ',
  'ウォーキング',
  'ジョギング',
  'ランニング',
  'マラソン',
  'サイクリング',
  '自転車',
  'エアロバイク',
  '水泳',
  'スイミング',
  '縄跳び',
  'なわとび',
  'トレッドミル',
  'ハイキング',
  '有酸素',
  'ステッパー',
  '踏み台昇降',
  '階段昇降',
];

/// 指定した部位の定番種目一覧を返す。
List<ExercisePreset> presetsForBodyPart(ExerciseBodyPart bodyPart) {
  return workoutExercisePresets
      .where((preset) => preset.bodyPart == bodyPart)
      .toList();
}

/// 検索文字列に一致する定番種目を返す（表記ゆれ・同義語・完全一致/前方一致優先に対応）。
List<ExercisePreset> searchExercisePresets(String query) {
  return rankSearchItems<ExercisePreset>(
    items: workoutExercisePresets,
    query: query,
    primaryTextOf: (preset) => preset.name,
    extraTextsOf: (preset) => [preset.bodyPart.label, ...preset.keywords],
    domain: SearchDomain.workout,
  );
}

/// 過去の自由入力種目名と定番プリセットを統合して検索候補名一覧を返す純粋関数。
///
/// 表記ゆれ（かな/カナ・長音・小書き・同義語）に対応し、
/// 完全一致・前方一致を上位に並べつつ、同点では最近使った種目を優先する。
List<String> searchExerciseNames({
  required String query,
  List<String> recentNames = const [],
  int limit = 6,
}) {
  final trimmed = query.trim();
  if (trimmed.isEmpty || limit <= 0) {
    return const [];
  }

  final recentSet = <String>{};
  final candidates = <({String name, List<String> extra, bool isRecent})>[];
  final seen = <String>{};

  for (final rawName in recentNames) {
    final name = rawName.trim();
    if (name.isEmpty || !seen.add(name)) {
      continue;
    }
    recentSet.add(name);
    final preset = findExercisePresetByName(name);
    candidates.add((
      name: name,
      extra: preset != null ? [preset.bodyPart.label, ...preset.keywords] : const [],
      isRecent: true,
    ));
  }

  for (final preset in workoutExercisePresets) {
    if (!seen.add(preset.name)) {
      continue;
    }
    candidates.add((
      name: preset.name,
      extra: [preset.bodyPart.label, ...preset.keywords],
      isRecent: false,
    ));
  }

  final ranked = rankSearchItems<({String name, List<String> extra, bool isRecent})>(
    items: candidates,
    query: trimmed,
    primaryTextOf: (entry) => entry.name,
    extraTextsOf: (entry) => entry.extra,
    domain: SearchDomain.workout,
    tieBreaker: (a, b) {
      if (a.isRecent != b.isRecent) {
        return a.isRecent ? -1 : 1;
      }
      return 0;
    },
  );

  return ranked.take(limit).map((entry) => entry.name).toList();
}

/// 種目名からプリセット定義を引く。見つからなければ null を返す。
ExercisePreset? findExercisePresetByName(String exerciseName) {
  final normalized = exerciseName.trim();
  for (final preset in workoutExercisePresets) {
    if (preset.name == normalized) {
      return preset;
    }
  }
  return null;
}

/// 表記ゆれを含めてプリセット定義を引く（METs・負荷係数推定用）。
ExercisePreset? _findPresetLoosely(String exerciseName) {
  final exact = findExercisePresetByName(exerciseName);
  if (exact != null) {
    return exact;
  }
  final compact = normalizeSearchCompact(exerciseName);
  if (compact.isEmpty) {
    return null;
  }
  for (final preset in workoutExercisePresets) {
    if (normalizeSearchCompact(preset.name) == compact) {
      return preset;
    }
    for (final keyword in preset.keywords) {
      if (normalizeSearchCompact(keyword) == compact) {
        return preset;
      }
    }
  }
  return null;
}

/// 種目名から有酸素運動かどうかを推定する純粋関数。
///
/// プリセットに一致すればその定義を用い、自由入力名でも「散歩」「ランニング」「水泳」等の
/// 代表的な語が含まれていれば true を返す。
bool inferIsCardioExercise(String exerciseName) {
  final preset = _findPresetLoosely(exerciseName);
  if (preset != null) {
    return preset.isCardio;
  }
  final compact = normalizeSearchCompact(exerciseName);
  if (compact.isEmpty) {
    return false;
  }
  return _cardioKeywordHints.any(
    (hint) => compact.contains(normalizeSearchCompact(hint)),
  );
}

/// 種目名から自重種目かどうかを推定する純粋関数。
///
/// プリセットに一致すればその定義を用い、自由入力名でも「自重」「腕立て」「アブローラー」等の
/// 代表的な語が含まれていれば true を返す（有酸素運動は除外）。
bool inferIsBodyweightExercise(String exerciseName) {
  final preset = _findPresetLoosely(exerciseName);
  if (preset != null) {
    return preset.isBodyweight;
  }
  if (inferIsCardioExercise(exerciseName)) {
    return false;
  }
  final compact = normalizeSearchCompact(exerciseName);
  if (compact.isEmpty) {
    return false;
  }
  return _bodyweightKeywordHints.any(
    (hint) => compact.contains(normalizeSearchCompact(hint)),
  );
}

/// 自重種目における体重に対する推定負荷係数を返す純粋関数。
///
/// プリセットに正の係数が定義されていればそれを使い、未定義種目は
/// [defaultBodyweightFactor]（0.50）を返す。
double resolveBodyweightFactor(String exerciseName) {
  final preset = _findPresetLoosely(exerciseName);
  if (preset != null && preset.bodyweightFactor > 0) {
    return preset.bodyweightFactor;
  }
  return defaultBodyweightFactor;
}

/// 種目名に応じた消費カロリー推定用の METs 目安を返す純粋関数。
double resolveExerciseMets(String exerciseName, {bool isCardio = false}) {
  final preset = _findPresetLoosely(exerciseName);
  if (preset != null) {
    return preset.mets;
  }
  return isCardio ? defaultCardioMets : defaultWorkoutMets;
}

/// 種目名に応じた 1回あたり動作秒数・セット間休憩秒数の目安を返す純粋関数。
({double secondsPerRep, int restSecondsPerSet}) resolveExerciseTiming(
  String exerciseName,
) {
  final preset = _findPresetLoosely(exerciseName);
  if (preset != null) {
    return (
      secondsPerRep: preset.secondsPerRep,
      restSecondsPerSet: preset.restSecondsPerSet,
    );
  }
  return (secondsPerRep: 3.0, restSecondsPerSet: 60);
}

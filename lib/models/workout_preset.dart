/// 筋トレ種目の対象部位（プリセット分類用）。
enum ExerciseBodyPart {
  chest('胸'),
  back('背中'),
  legs('脚'),
  shoulders('肩'),
  arms('腕'),
  abs('腹筋');

  final String label;

  const ExerciseBodyPart(this.label);
}

/// 定番の筋トレ種目プリセット。
///
/// 検索や部位別チップからの候補提示に使う。自由入力の種目も引き続き登録できる。
class ExercisePreset {
  final String name;
  final ExerciseBodyPart bodyPart;

  /// ひらがな・別名などの検索用キーワード。
  final List<String> keywords;

  /// 自重トレーニングかどうか（初回入力時の初期重量 0kg 判定に使用）。
  final bool isBodyweight;

  const ExercisePreset({
    required this.name,
    required this.bodyPart,
    this.keywords = const [],
    this.isBodyweight = false,
  });
}

/// 部位別の定番種目リスト（全22種目）。
const List<ExercisePreset> workoutExercisePresets = [
  // 胸
  ExercisePreset(
    name: 'ベンチプレス',
    bodyPart: ExerciseBodyPart.chest,
    keywords: ['べんちぷれす', 'bench'],
  ),
  ExercisePreset(
    name: 'インクラインダンベルプレス',
    bodyPart: ExerciseBodyPart.chest,
    keywords: ['いんくらいん', 'だんべるぷれす'],
  ),
  ExercisePreset(
    name: 'ダンベルフライ',
    bodyPart: ExerciseBodyPart.chest,
    keywords: ['だんべるふらい', 'ふらい'],
  ),
  ExercisePreset(
    name: '腕立て伏せ',
    bodyPart: ExerciseBodyPart.chest,
    keywords: ['うでたてふせ', 'プッシュアップ', 'ぷっしゅあっぷ'],
    isBodyweight: true,
  ),

  // 背中
  ExercisePreset(
    name: 'デッドリフト',
    bodyPart: ExerciseBodyPart.back,
    keywords: ['でっどりふと', 'deadlift'],
  ),
  ExercisePreset(
    name: '懸垂',
    bodyPart: ExerciseBodyPart.back,
    keywords: ['けんすい', 'チンニング', 'ちんにんぐ', 'プルアップ'],
    isBodyweight: true,
  ),
  ExercisePreset(
    name: 'ラットプルダウン',
    bodyPart: ExerciseBodyPart.back,
    keywords: ['らっとぷるだうん', 'らっと'],
  ),
  ExercisePreset(
    name: 'ベントオーバーロウ',
    bodyPart: ExerciseBodyPart.back,
    keywords: ['べんとおーばーろう', 'ローイング', 'ろういんぐ'],
  ),

  // 脚
  ExercisePreset(
    name: 'スクワット',
    bodyPart: ExerciseBodyPart.legs,
    keywords: ['すくわっと', 'squat'],
  ),
  ExercisePreset(
    name: 'レッグプレス',
    bodyPart: ExerciseBodyPart.legs,
    keywords: ['れっぐぷれす'],
  ),
  ExercisePreset(
    name: 'ブルガリアンスクワット',
    bodyPart: ExerciseBodyPart.legs,
    keywords: ['ぶるがりあんすくわっと', 'ぶるがりあん'],
  ),
  ExercisePreset(
    name: 'ルーマニアンデッドリフト',
    bodyPart: ExerciseBodyPart.legs,
    keywords: ['るーまにあんでっどりふと', 'rdl'],
  ),

  // 肩
  ExercisePreset(
    name: 'ショルダープレス',
    bodyPart: ExerciseBodyPart.shoulders,
    keywords: ['しょるだーぷれす', 'かた'],
  ),
  ExercisePreset(
    name: 'サイドレイズ',
    bodyPart: ExerciseBodyPart.shoulders,
    keywords: ['さいどれいず'],
  ),
  ExercisePreset(
    name: 'リアレイズ',
    bodyPart: ExerciseBodyPart.shoulders,
    keywords: ['りあれいず'],
  ),

  // 腕
  ExercisePreset(
    name: 'アームカール',
    bodyPart: ExerciseBodyPart.arms,
    keywords: ['あーむかーる', 'ダンベルカール', 'だんべるかーる', '二頭筋'],
  ),
  ExercisePreset(
    name: 'ハンマーカール',
    bodyPart: ExerciseBodyPart.arms,
    keywords: ['はんまーかーる'],
  ),
  ExercisePreset(
    name: 'トライセプスエクステンション',
    bodyPart: ExerciseBodyPart.arms,
    keywords: ['とらいせぷす', '三頭筋'],
  ),
  ExercisePreset(
    name: 'ディップス',
    bodyPart: ExerciseBodyPart.arms,
    keywords: ['でぃっぷす'],
    isBodyweight: true,
  ),

  // 腹筋
  ExercisePreset(
    name: 'クランチ',
    bodyPart: ExerciseBodyPart.abs,
    keywords: ['くらんち', 'ふっきん'],
    isBodyweight: true,
  ),
  ExercisePreset(
    name: 'レッグレイズ',
    bodyPart: ExerciseBodyPart.abs,
    keywords: ['れっぐれいず', 'かふくぶ'],
    isBodyweight: true,
  ),
  ExercisePreset(
    name: 'アブローラー',
    bodyPart: ExerciseBodyPart.abs,
    keywords: ['あぶろーらー', '腹筋ローラー'],
    isBodyweight: true,
  ),
];

/// 指定した部位の定番種目一覧を返す。
List<ExercisePreset> presetsForBodyPart(ExerciseBodyPart bodyPart) {
  return workoutExercisePresets
      .where((preset) => preset.bodyPart == bodyPart)
      .toList();
}

/// 検索文字列に一致する定番種目を返す（種目名・キーワード・部位名で部分一致）。
List<ExercisePreset> searchExercisePresets(String query) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) {
    return const [];
  }

  return workoutExercisePresets.where((preset) {
    if (preset.name.toLowerCase().contains(normalized)) {
      return true;
    }
    if (preset.bodyPart.label.toLowerCase().contains(normalized)) {
      return true;
    }
    return preset.keywords.any(
      (keyword) => keyword.toLowerCase().contains(normalized),
    );
  }).toList();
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

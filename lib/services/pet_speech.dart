import '../models/meal.dart';
import '../models/pet.dart';

/// キャラのセリフ種別。
///
/// 優先順位の高いものから順に判定する。
enum PetSpeechCategory {
  /// 最終記録から2日以上空いている（寂しがる）
  lonely,

  /// 今日の筋トレ予定があるのに実績がまだ無い（責めずに軽く促す）
  plannedWorkout,

  /// 今日まだ記録がなく、朝の食生活スタートを促す
  promptMorning,

  /// 今日まだ記録がなく、昼食の記録を促す
  promptNoon,

  /// 今日まだ記録がなく、夕食・1日の記録を促す
  promptNight,

  /// PFCの偏り: タンパク質不足
  lowProtein,

  /// PFCの偏り: 脂質過多
  highFat,

  /// PFCの偏り: 炭水化物不足
  lowCarbs,

  /// 今日のPFCバランスが良い
  goodBalance,

  /// 連続記録中（継続を褒める）
  streak,

  /// 今日の記録完了に対する通常の応援（フォールバック）
  cheer,
}

/// PFCの偏り・バランス判定に使うしきい値。
/// 理想比（P20% / F25% / C55%）と厚生労働省の目安範囲（P13-20% / F20-30% / C50-65%）を基に定義。
const double _lowProteinRatioThreshold = 0.13;
const double _highFatRatioThreshold = 0.35;
const double _lowCarbsRatioThreshold = 0.40;
const double _goodBalanceScoreThreshold = 0.75;

/// 育成状態・今日の栄養サマリー・現在時刻から、キャラのセリフ種別を判定する純粋関数。
///
/// 優先順位:
/// 1. 最終記録から2日以上空いている → [PetSpeechCategory.lonely]
/// 2. 今日の筋トレ予定があるのに実績がまだ無い → [PetSpeechCategory.plannedWorkout]
/// 3. 今日まだ記録がない → 時間帯に応じた催促（朝/昼/夜）
/// 4. PFCの偏りが大きい → 最も偏りが大きい栄養素をやさしく案内
/// 5. PFCバランスが良い → [PetSpeechCategory.goodBalance]
/// 6. 連続記録中（2日以上） → [PetSpeechCategory.streak]
/// 7. その他 → [PetSpeechCategory.cheer]
PetSpeechCategory resolvePetSpeechCategory({
  required PetState petState,
  required NutritionSummary todaySummary,
  required DateTime now,
  int todayMealCount = 0,
  int todayPlannedWorkoutCount = 0,
  int todayDoneWorkoutCount = 0,
}) {
  // 1. 記録が2日以上空いている（衰退が発生する日数と同じ境界で揃える）
  if (petState.lastRecordDate != null) {
    final elapsedDays = _calendarDaysBetween(petState.lastRecordDate!, now);
    if (elapsedDays >= 2) {
      return PetSpeechCategory.lonely;
    }
  }

  // 2. 今日の筋トレ予定があるのに実績がまだ無い日は、軽く背中を押す
  if (todayPlannedWorkoutCount > 0 && todayDoneWorkoutCount == 0) {
    return PetSpeechCategory.plannedWorkout;
  }

  // 3. 今日まだ食事記録がない
  final hasTodayMeal =
      todaySummary.calories > 0 ||
      todaySummary.totalPfcKcal > 0 ||
      todayMealCount > 0;
  if (!hasTodayMeal) {
    return _promptCategoryForHour(now.hour);
  }

  // 4. PFCの偏りが大きい場合は、理想比からのズレが最も大きい項目を指摘する
  if (todaySummary.totalPfcKcal > 0) {
    final skewCategory = _detectPfcSkew(todaySummary);
    if (skewCategory != null) {
      return skewCategory;
    }

    // 5. バランスが良い（pet_growth.dart と同じ理想比からのズレ合計で評価）
    final deviation =
        (todaySummary.proteinRatio - idealProteinRatio).abs() +
        (todaySummary.fatRatio - idealFatRatio).abs() +
        (todaySummary.carbsRatio - idealCarbsRatio).abs();
    final balanceScore = (1.0 - deviation).clamp(0.0, 1.0);
    if (balanceScore >= _goodBalanceScoreThreshold) {
      return PetSpeechCategory.goodBalance;
    }
  }

  // 6. 連続記録中（2日以上継続している）
  if (petState.streakDays >= 2) {
    return PetSpeechCategory.streak;
  }

  // 7. 記録できたこと自体を褒めるフォールバック
  return PetSpeechCategory.cheer;
}

/// 育成状態・今日の栄養サマリー・現在時刻から、キャラのセリフを1つ返す純粋関数。
///
/// 乱数は使わず、日付と今日の記録件数から決定的に選ぶため、
/// テストしやすく日替わりで自然なバリエーションが出る。
String generatePetSpeech({
  required PetState petState,
  required NutritionSummary todaySummary,
  required DateTime now,
  int todayMealCount = 0,
  int todayPlannedWorkoutCount = 0,
  int todayDoneWorkoutCount = 0,
}) {
  final category = resolvePetSpeechCategory(
    petState: petState,
    todaySummary: todaySummary,
    now: now,
    todayMealCount: todayMealCount,
    todayPlannedWorkoutCount: todayPlannedWorkoutCount,
    todayDoneWorkoutCount: todayDoneWorkoutCount,
  );

  // 2020-01-01 からの経過日数 + 今日の記録件数をインデックスの種にすることで、
  // 同じ条件なら必ず同じセリフを返しつつ、日替わり・記録ごとに変化させる。
  final daySeed = _calendarDaysBetween(DateTime(2020, 1, 1), now);
  final seed = (daySeed + todayMealCount + todayPlannedWorkoutCount).abs();

  if (category == PetSpeechCategory.streak) {
    final streakLines = _streakSpeechTemplates(petState.streakDays);
    return streakLines[seed % streakLines.length];
  }

  final candidates = _speechCandidates[category]!;
  return candidates[seed % candidates.length];
}

PetSpeechCategory _promptCategoryForHour(int hour) {
  // 5:00〜10:59 を朝、11:00〜16:59 を昼、17:00〜4:59 を夜とする
  if (hour >= 5 && hour < 11) {
    return PetSpeechCategory.promptMorning;
  }
  if (hour >= 11 && hour < 17) {
    return PetSpeechCategory.promptNoon;
  }
  return PetSpeechCategory.promptNight;
}

PetSpeechCategory? _detectPfcSkew(NutritionSummary summary) {
  final deviations = <PetSpeechCategory, double>{};

  if (summary.proteinRatio < _lowProteinRatioThreshold) {
    deviations[PetSpeechCategory.lowProtein] =
        idealProteinRatio - summary.proteinRatio;
  }
  if (summary.fatRatio > _highFatRatioThreshold) {
    deviations[PetSpeechCategory.highFat] = summary.fatRatio - idealFatRatio;
  }
  if (summary.carbsRatio < _lowCarbsRatioThreshold) {
    deviations[PetSpeechCategory.lowCarbs] =
        idealCarbsRatio - summary.carbsRatio;
  }

  if (deviations.isEmpty) {
    return null;
  }

  // 複数の偏りが重なった場合は、理想比からの乖離が最も大きい項目を優先する
  PetSpeechCategory worstCategory = deviations.keys.first;
  double maxDeviation = deviations[worstCategory]!;
  for (final entry in deviations.entries) {
    if (entry.value > maxDeviation) {
      worstCategory = entry.key;
      maxDeviation = entry.value;
    }
  }
  return worstCategory;
}

/// 2つの日時のカレンダー日数の差（`to - from`）を返す。
/// UTCの0時同士で差分を取ることで、時刻ズレによる1日誤差を防ぐ。
int _calendarDaysBetween(DateTime from, DateTime to) {
  final fromUtc = DateTime.utc(from.year, from.month, from.day);
  final toUtc = DateTime.utc(to.year, to.month, to.day);
  return toUtc.difference(fromUtc).inDays;
}

List<String> _streakSpeechTemplates(int streakDays) {
  return [
    '$streakDays日連続で記録中！すごいペースだよ！',
    'わーい、$streakDays日つづいてるね！この調子だよ〜',
    '$streakDays日連続キープ中！毎日コツコツえらいっ',
  ];
}

/// 各カテゴリのセリフ候補。
/// 設計思想「測らなくても続く」に合わせ、明るく短く・説教にならない口調に統一する。
const Map<PetSpeechCategory, List<String>> _speechCandidates = {
  PetSpeechCategory.lonely: [
    '久しぶり！また一緒にごはん記録しよ〜',
    'ちょっと寂しかったよ！今日からまたゆるっと再開しよ',
    'おかえり！1品だけでも記録してくれたらうれしいな',
  ],
  PetSpeechCategory.plannedWorkout: [
    '今日のトレ予定が入ってるよ！無理ないペースでやってみよ〜',
    '今日の予定メニュー、気が向いたら1種目から始めてみよっか！',
    'トレ予定がある日だね！準備ができたら軽めにスタートしよ〜',
  ],
  PetSpeechCategory.promptMorning: [
    'おはよう！朝ごはん、ざっくりでも記録してみよ？',
    'いい朝だね！何か食べたら教えてね',
    'おはよ〜！まずは軽めに1品からスタートしよ',
  ],
  PetSpeechCategory.promptNoon: [
    'こんにちは！お昼ごはん何食べた？',
    'おなかすいたね〜！ランチをメモしてみよ',
    'やっほー！今日のごはん、だいたいでいいから教えてね',
  ],
  PetSpeechCategory.promptNight: [
    'こんばんは！今日の夜ごはんは何かな？',
    'おつかれさま！今日食べたもの、ざっくり残しておこ',
    'もう夜だね〜！1食だけでも記録すると元気になるよ',
  ],
  PetSpeechCategory.lowProtein: [
    '次は卵やお肉、豆腐をちょっと足すとパワー全開だよ！',
    'タンパク質がもう少しあると元気モリモリになれそう！',
    'お魚や豆類を1品プラスすると、さらにいい感じだよ〜',
  ],
  PetSpeechCategory.highFat: [
    '脂質がちょっと多めかも！次はさっぱり系にしよっか',
    'こってり美味しかったね！次は軽めのメニューもおすすめだよ',
    '油もの多めの日だね！次は野菜や和食でバランスとれそう',
  ],
  PetSpeechCategory.lowCarbs: [
    'ごはんやパンも少し食べると、スタミナがぐんと伸びるよ！',
    'エネルギー源の炭水化物が少なめかも！しっかり補給しよ',
    'おにぎり1個でも足すと、元気が長持ちするよ〜',
  ],
  PetSpeechCategory.goodBalance: [
    'バランスばっちり！元気いっぱい育ってるよ！',
    'すごくいい配分だね！今日の栄養、大満足だよ〜',
    'ナイスバランス！この調子で楽しく続けよっ',
  ],
  PetSpeechCategory.cheer: [
    '今日も記録ありがとう！続けるだけでえらいよ〜',
    'ごはん記録できたね！それだけでぐんと成長するよ',
    'バッチリ記録できたね！今日も楽しくいこ〜',
  ],
};

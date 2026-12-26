import 'dart:math' as math;

import '../models/meal.dart';
import '../models/pet.dart';
import '../models/workout.dart';

// ---------------------------------------------------------------------------
// 数値バランスの定数と根拠
// ---------------------------------------------------------------------------

/// Lv.1 -> Lv.2 に必要な基本経験値。
/// 1食 20〜30 EXP × 1日3食 = 1日 60〜90 EXP のため、
/// 1〜2日の継続で最初のレベルアップを体感できる 100 に設定する。
const int baseExpToNextLevel = 100;

/// レベルが1上がるごとに追加される必要経験値。
/// 指数関数ではなく +20 ずつの緩やかな線形増加にすることで、
/// 高レベルになっても成長実感が途切れにくく、式も暗算で説明できる。
const int expIncrementPerLevel = 20;

/// 食事1件の記録でもらえる基礎経験値。
/// 設計思想「正確さより継続」に基づき、どんな食事でも記録すれば
/// 最大経験値（30）の 2/3 にあたる 20 EXP を必ず獲得できる。
const int baseMealExp = 20;

/// PFCバランスが良いときに加算される最大ボーナス経験値。
/// 基礎20に対して最大+10に抑えることで、「完璧な食事でなくても損をしにくい」
/// かつ「バランスを意識する動機も残る」配分にする。
const int maxPfcBonusExp = 10;

/// 1食あたり各パラメータに与える最大成長量。
/// 衰退が1日あたり -0.5 なので、数日休んでも1〜2食の記録で取り戻せる大きさにする。
const double maxParameterGainPerMeal = 5.0;

/// 筋トレ1種目の記録でもらえる基礎経験値。
/// 食事と同じく「正確さより継続」の思想に基づき、自重や軽い重量でも
/// 記録した時点で必ず 15 EXP を獲得できる。
/// 1回のトレーニングで 3〜5 種目記録すると 45〜125 EXP となり、
/// 1日の食事（60〜90 EXP）と同程度のテンポでレベルアップを体感できる。
const int baseWorkoutExp = 15;

/// トレーニングボリュームに応じて加算される最大ボーナス経験値。
/// 基礎 15 EXP に対して最大 +10 EXP（合計 15〜25 EXP）とすることで、
/// 初心者・自重トレでも損をしにくく、高ボリュームへの挑戦意欲も残す。
const int maxWorkoutVolumeBonusExp = 10;

/// 筋トレ1種目の記録でもらえる基礎の筋肉パラメータ増加量。
/// 自重トレーニング（重量 0kg）などボリューム計算が 0 になる種目でも、
/// 実施して記録した分だけ確実に筋肉パラメータが伸びるようにする。
const double baseWorkoutMuscleGain = 1.0;

/// ボリュームに応じて追加される筋肉パラメータの最大増加量。
/// 基礎 1.0 + 最大 4.0 = 最大 5.0 となり、食事1食の最大成長量（5.0）と
/// 同じスケールに揃えてバランス崩壊を防ぐ。
const double maxWorkoutVolumeMuscleGain = 4.0;

/// ボリュームボーナスが上限（100%）に達する基準ボリューム（kg）。
/// 例: 60kg × 8回 × 3セット = 1,440kg で約72%、100kg × 10回 × 2セット = 2,000kg で上限。
/// 一般的なフリーウェイト1種目の実測ボリュームを基に、暗算しやすい切りの良い値に設定。
const double workoutVolumeReference = 2000.0;

/// 有酸素運動1種目の記録でもらえる基礎経験値。
/// 筋トレと同じく「正確さより継続」に基づき、短い散歩でも 15 EXP を必ず獲得できる。
const int baseCardioExp = 15;

/// 有酸素運動の実施時間に応じて加算される最大ボーナス経験値（合計 15〜25 EXP）。
const int maxCardioDurationBonusExp = 10;

/// 有酸素運動1種目の記録でもらえる基礎のスタミナパラメータ増加量。
const double baseCardioStaminaGain = 1.0;

/// 実施時間に応じて追加されるスタミナパラメータの最大増加量。
/// 基礎 1.0 + 最大 4.0 = 最大 5.0 となり、食事・筋トレと同一スケールに揃える。
const double maxCardioDurationStaminaGain = 4.0;

/// 有酸素ボーナスが上限（100%）に達する基準実施時間（分）。
/// 例: 30分で50%、60分で上限100%となる暗算しやすい値に設定。
const double cardioDurationReferenceMinutes = 60.0;

/// 記録が空いた1日あたりのパラメータ減少量。
/// 記録が途切れてもキャラは死なず、少し元気をなくす程度にとどめるため緩やかに設定。
const double decayPerMissedDay = 0.5;

/// 衰退時のパラメータ下限。
/// ゼロ以下にはせず、初期値と同じ 1.0 を下限として維持する。
const double minParameterAfterDecay = PetState.initialParameter;

// 理想のPFCエネルギー比（厚生労働省「日本人の食事摂取基準」の目安範囲内）。
// P: 13〜20%, F: 20〜30%, C: 50〜65% の中から説明しやすい切りの良い値を選ぶ。
const double _idealProteinRatio = 0.20;
const double _idealFatRatio = 0.25;
const double _idealCarbsRatio = 0.55;

/// 次レベルまでに必要な経験値を返す。
///
/// 式: `100 + (level - 1) * 20`
/// 例: Lv.1 -> 100, Lv.2 -> 120, Lv.3 -> 140
int expToNextLevel(int level) {
  final safeLevel = level < 1 ? 1 : level;
  return baseExpToNextLevel + (safeLevel - 1) * expIncrementPerLevel;
}

/// 食事1件分の成長（経験値・レベルアップ・3パラメータ・連続記録日数）を反映した
/// 新しい [PetState] を返す純粋関数。
PetState applyMeal(PetState state, Meal meal) {
  // 1. PFCエネルギー比とバランススコア（0.0〜1.0）を計算する
  // タンパク質 4kcal/g、脂質 9kcal/g、炭水化物 4kcal/g としてエネルギー比を求める
  final proteinKcal = meal.protein * 4.0;
  final fatKcal = meal.fat * 9.0;
  final carbsKcal = meal.carbs * 4.0;
  final totalPfcKcal = proteinKcal + fatKcal + carbsKcal;

  double proteinRatio = 0.0;
  double carbsRatio = 0.0;
  double balanceScore = 0.0;

  if (totalPfcKcal > 0) {
    proteinRatio = proteinKcal / totalPfcKcal;
    final fatRatio = fatKcal / totalPfcKcal;
    carbsRatio = carbsKcal / totalPfcKcal;

    // 理想比（P20% / F25% / C55%）とのズレの合計が小さいほど 1.0 に近づく
    final deviation =
        (proteinRatio - _idealProteinRatio).abs() +
        (fatRatio - _idealFatRatio).abs() +
        (carbsRatio - _idealCarbsRatio).abs();
    balanceScore = (1.0 - deviation).clamp(0.0, 1.0);
  }

  // 2. 経験値加算とレベルアップ判定（複数レベルアップにも対応）
  final bonusExp = (balanceScore * maxPfcBonusExp).round();
  final gainedExp = baseMealExp + bonusExp;
  final (nextLevel, nextExp) = _addExpAndLevelUp(
    state.level,
    state.exp,
    gainedExp,
  );

  // 3. パラメータ成長
  // タンパク質割合が高いほど muscle、炭水化物割合が高いほど stamina、
  // PFCバランスが良いほど balance が伸びる
  final nextMuscle = state.muscle + proteinRatio * maxParameterGainPerMeal;
  final nextStamina = state.stamina + carbsRatio * maxParameterGainPerMeal;
  final nextBalance = state.balance + balanceScore * maxParameterGainPerMeal;

  // 4. 連続記録日数と最終記録日の更新（食事・筋トレ共通）
  final (nextStreakDays, nextLastRecordDate) = _updateStreak(
    currentStreakDays: state.streakDays,
    lastRecordDate: state.lastRecordDate,
    recordDate: meal.date,
  );

  return state.copyWith(
    level: nextLevel,
    exp: nextExp,
    muscle: nextMuscle,
    stamina: nextStamina,
    balance: nextBalance,
    streakDays: nextStreakDays,
    lastRecordDate: nextLastRecordDate,
  );
}

/// トレーニング（筋トレ / 有酸素）1種目分の成長を反映した新しい [PetState] を返す純粋関数。
///
/// - 予定（planned）のままでは経験値・パラメータ・連続記録を更新しない
/// - 筋トレ（非有酸素）: 基礎経験値 + ボリューム比例ボーナス、および muscle へ寄与（stamina/balance は不変）
/// - 有酸素運動: 基礎経験値 + 時間比例ボーナス、および stamina へ寄与（muscle/balance は不変）
/// - 連続記録日数は食事・筋トレ・有酸素で共通に更新する
PetState applyWorkout(PetState state, Workout workout) {
  // 育成連動は実績（done）を記録したときだけ発火し、予定登録だけでは経験値を与えない
  if (!workout.isDone) {
    return state;
  }

  // 連続記録日数と最終記録日の更新（食事・筋トレ・有酸素で共通）
  final (nextStreakDays, nextLastRecordDate) = _updateStreak(
    currentStreakDays: state.streakDays,
    lastRecordDate: state.lastRecordDate,
    recordDate: workout.date,
  );

  // 有酸素運動は実施時間に応じて経験値とスタミナ（stamina）を伸ばす
  if (workout.isCardio) {
    final safeMinutes = (workout.durationMinutes ?? 0) > 0
        ? workout.durationMinutes!.toDouble()
        : 0.0;
    final durationRatio = (safeMinutes / cardioDurationReferenceMinutes).clamp(
      0.0,
      1.0,
    );

    final bonusExp = (durationRatio * maxCardioDurationBonusExp).round();
    final gainedExp = baseCardioExp + bonusExp;
    final (nextLevel, nextExp) = _addExpAndLevelUp(
      state.level,
      state.exp,
      gainedExp,
    );

    final staminaGain =
        baseCardioStaminaGain + durationRatio * maxCardioDurationStaminaGain;

    return state.copyWith(
      level: nextLevel,
      exp: nextExp,
      stamina: state.stamina + staminaGain,
      streakDays: nextStreakDays,
      lastRecordDate: nextLastRecordDate,
    );
  }

  // 1. 総ボリュームからボーナス係数（0.0〜1.0）を算出する
  final safeVolume = workout.volume > 0 ? workout.volume : 0.0;
  final volumeRatio = (safeVolume / workoutVolumeReference).clamp(0.0, 1.0);

  // 2. 経験値加算とレベルアップ判定
  final bonusExp = (volumeRatio * maxWorkoutVolumeBonusExp).round();
  final gainedExp = baseWorkoutExp + bonusExp;
  final (nextLevel, nextExp) = _addExpAndLevelUp(
    state.level,
    state.exp,
    gainedExp,
  );

  // 3. 筋肉パラメータの成長（基礎増加 + ボリューム比例増加）
  final muscleGain =
      baseWorkoutMuscleGain + volumeRatio * maxWorkoutVolumeMuscleGain;
  final nextMuscle = state.muscle + muscleGain;

  return state.copyWith(
    level: nextLevel,
    exp: nextExp,
    muscle: nextMuscle,
    streakDays: nextStreakDays,
    lastRecordDate: nextLastRecordDate,
  );
}

/// 経験値を加算し、必要経験値に達した分だけレベルアップさせた (level, exp) を返す。
(int, int) _addExpAndLevelUp(int currentLevel, int currentExp, int gainedExp) {
  var nextLevel = currentLevel < 1 ? 1 : currentLevel;
  var nextExp = currentExp + gainedExp;
  while (nextExp >= expToNextLevel(nextLevel)) {
    nextExp -= expToNextLevel(nextLevel);
    nextLevel += 1;
  }
  return (nextLevel, nextExp);
}

/// 記録日に応じて連続記録日数と最終記録日を更新する（食事・筋トレ共通）。
(int, DateTime?) _updateStreak({
  required int currentStreakDays,
  required DateTime? lastRecordDate,
  required DateTime recordDate,
}) {
  final recordDay = dateOnly(recordDate);
  var nextStreakDays = currentStreakDays;
  DateTime? nextLastRecordDate = lastRecordDate;

  if (lastRecordDate == null) {
    // 初回記録
    nextStreakDays = 1;
    nextLastRecordDate = recordDay;
  } else {
    final diffDays = _calendarDaysBetween(lastRecordDate, recordDay);
    if (diffDays == 0) {
      // 同日の追加記録は連続日数を据え置く（万が一0なら1に補正）
      nextStreakDays = currentStreakDays > 0 ? currentStreakDays : 1;
      nextLastRecordDate = dateOnly(lastRecordDate);
    } else if (diffDays == 1) {
      // 翌日の記録なら連続日数を +1
      nextStreakDays = currentStreakDays + 1;
      nextLastRecordDate = recordDay;
    } else if (diffDays >= 2) {
      // 2日以上空いたら連続日数を 1 に戻す
      nextStreakDays = 1;
      nextLastRecordDate = recordDay;
    }
    // diffDays < 0（過去日の記録を後から追加した場合）は、
    // 最新の最終記録日と連続日数を巻き戻さないよう据え置く
  }

  return (nextStreakDays, nextLastRecordDate);
}

/// 最終記録日から空いた日数に応じて3パラメータを緩やかに下げる純粋関数。
///
/// - 記録当日・翌日（経過1日以内）は猶予期間として下げない
/// - 2日以上空いた場合、`空いた日数（経過日数 - 1）× 0.5` だけ下げる
/// - 下限（[minParameterAfterDecay] = 1.0）を下回らない（ゼロ以下にはしない）
/// - レベルと経験値は絶対に下げない
PetState applyDecay(PetState state, DateTime today) {
  if (state.lastRecordDate == null) {
    return state;
  }

  final elapsedDays = _calendarDaysBetween(state.lastRecordDate!, today);
  // 当日または翌日までは連続記録の猶予内なので衰退させない
  if (elapsedDays <= 1) {
    return state;
  }

  final missedDays = elapsedDays - 1;
  final decayAmount = missedDays * decayPerMissedDay;

  return state.copyWith(
    muscle: _decayParameter(state.muscle, decayAmount),
    stamina: _decayParameter(state.stamina, decayAmount),
    balance: _decayParameter(state.balance, decayAmount),
  );
}

/// 2つの日時のカレンダー日数の差（`to - from`）を返す。
/// UTCの0時同士で差分を取ることで、サマータイム等の時刻ズレによる1日誤差を防ぐ。
int _calendarDaysBetween(DateTime from, DateTime to) {
  final fromUtc = DateTime.utc(from.year, from.month, from.day);
  final toUtc = DateTime.utc(to.year, to.month, to.day);
  return toUtc.difference(fromUtc).inDays;
}

/// パラメータを [decayAmount] だけ下げる。下限（[minParameterAfterDecay]）未満にはしない。
double _decayParameter(double current, double decayAmount) {
  if (current <= minParameterAfterDecay) {
    return current;
  }
  return math.max(minParameterAfterDecay, current - decayAmount);
}

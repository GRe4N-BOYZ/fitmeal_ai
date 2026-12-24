import 'dart:math' as math;

import '../models/meal.dart';
import '../models/pet.dart';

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

  var nextLevel = state.level < 1 ? 1 : state.level;
  var nextExp = state.exp + gainedExp;
  while (nextExp >= expToNextLevel(nextLevel)) {
    nextExp -= expToNextLevel(nextLevel);
    nextLevel += 1;
  }

  // 3. パラメータ成長
  // タンパク質割合が高いほど muscle、炭水化物割合が高いほど stamina、
  // PFCバランスが良いほど balance が伸びる
  final nextMuscle = state.muscle + proteinRatio * maxParameterGainPerMeal;
  final nextStamina = state.stamina + carbsRatio * maxParameterGainPerMeal;
  final nextBalance = state.balance + balanceScore * maxParameterGainPerMeal;

  // 4. 連続記録日数と最終記録日の更新
  final mealDay = dateOnly(meal.date);
  var nextStreakDays = state.streakDays;
  DateTime? nextLastRecordDate = state.lastRecordDate;

  if (state.lastRecordDate == null) {
    // 初回記録
    nextStreakDays = 1;
    nextLastRecordDate = mealDay;
  } else {
    final diffDays = _calendarDaysBetween(state.lastRecordDate!, mealDay);
    if (diffDays == 0) {
      // 同日の追加記録は連続日数を据え置く（万が一0なら1に補正）
      nextStreakDays = state.streakDays > 0 ? state.streakDays : 1;
      nextLastRecordDate = dateOnly(state.lastRecordDate!);
    } else if (diffDays == 1) {
      // 翌日の記録なら連続日数を +1
      nextStreakDays = state.streakDays + 1;
      nextLastRecordDate = mealDay;
    } else if (diffDays >= 2) {
      // 2日以上空いたら連続日数を 1 に戻す
      nextStreakDays = 1;
      nextLastRecordDate = mealDay;
    }
    // diffDays < 0（過去日の食事を後から追加した場合）は、
    // 最新の最終記録日と連続日数を巻き戻さないよう据え置く
  }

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

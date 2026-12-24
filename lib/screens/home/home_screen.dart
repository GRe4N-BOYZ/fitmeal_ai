import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/meal.dart';
import '../../models/pet.dart';
import '../../services/meal_storage.dart';
import '../../services/pet_growth.dart';
import '../../services/pet_speech.dart';
import '../../services/pet_storage.dart';
import '../../widgets/meal_card.dart';
import '../../widgets/pet_character.dart';
import '../../widgets/stat_card.dart';

class HomeScreen extends StatefulWidget {
  // テストから基準日時を固定できるようにする任意パラメータ（通常時は現在日時を使用）
  final DateTime? initialDate;

  // タブ復帰時に直前のレベルと比較してレベルアップ演出を出すための任意パラメータ
  final int? previousLevel;
  final ValueChanged<int>? onPetLevelLoaded;

  const HomeScreen({
    super.key,
    this.initialDate,
    this.previousLevel,
    this.onPetLevelLoaded,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final PetStorage petStorage = PetStorage();
  final MealStorage mealStorage = MealStorage();

  PetState petState = const PetState();
  NutritionSummary todaySummary = const NutritionSummary();
  int todayMealCount = 0;

  bool _hasLoadedOnce = false;
  int _levelUpTrigger = 0;

  DateTime get _now => widget.initialDate ?? DateTime.now();
  DateTime get _today => dateOnly(_now);

  @override
  void initState() {
    super.initState();
    _loadHomeData();
  }

  Future<void> _loadHomeData() async {
    final loadedPet = await petStorage.loadPetState();
    final loadedMeals = await mealStorage.loadMeals();

    // 起動時・ホーム表示時に空いた日数分の衰退を反映する。
    // ここで保存まで上書きすると同日に何度もホームを開いたときに二重衰退するため、
    // 表示上の計算のみ行い、実際の保存更新は食事記録時にまとめて行う。
    final decayed = applyDecay(loadedPet, _today);

    final todayMeals = filterMealsByDate(loadedMeals, _today);
    var summary = const NutritionSummary();
    for (final meal in todayMeals) {
      summary = summary.add(meal);
    }

    if (!mounted) {
      return;
    }

    // 初回ロード時は親から渡された直前レベル、再読み込み時は画面上の前回レベルと比較する
    final baselineLevel = _hasLoadedOnce
        ? petState.level
        : widget.previousLevel;
    final didLevelUp = baselineLevel != null && decayed.level > baselineLevel;

    setState(() {
      petState = decayed;
      todaySummary = summary;
      todayMealCount = todayMeals.length;
      _hasLoadedOnce = true;
      if (didLevelUp) {
        _levelUpTrigger += 1;
      }
    });

    widget.onPetLevelLoaded?.call(decayed.level);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    final requiredExp = expToNextLevel(petState.level);
    final expProgress = (petState.exp / requiredExp).clamp(0.0, 1.0);
    final petMood = resolvePetMood(petState, _today);
    final speech = generatePetSpeech(
      petState: petState,
      todaySummary: todaySummary,
      now: _now,
      todayMealCount: todayMealCount,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text("FitMeal AI"),
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              // 状態・栄養に応じたセリフ吹き出し
              _SpeechBubble(text: speech),

              const SizedBox(height: 6),

              // 育成キャラクター表示（成長タイプ・レベル・コンディション・アニメーション）
              PetCharacter(
                growthType: petState.growthType,
                level: petState.level,
                mood: petMood,
                levelUpTrigger: _levelUpTrigger,
              ),

              const SizedBox(height: 12),

              // レベル（テーマの数値強調スタイルを適用）
              Text(
                "Lv.${petState.level}",
                style: textTheme.headlineMedium?.copyWith(
                  color: colorScheme.primary,
                ),
              ),

              const SizedBox(height: 4),

              // 成長タイプ
              Text(
                "成長タイプ：${petState.growthType.label}",
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),

              const SizedBox(height: 8),

              // 連続記録日数
              Container(
                key: const Key('home_streak_badge'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: petState.streakDays > 0
                      ? AppColors.calories.withValues(alpha: 0.12)
                      : colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.local_fire_department_rounded,
                      size: 16,
                      color: petState.streakDays > 0
                          ? AppColors.calories
                          : colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      "連続記録 ${petState.streakDays}日",
                      style: textTheme.labelMedium?.copyWith(
                        color: petState.streakDays > 0
                            ? AppColors.calories
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              // 経験値の進捗バー（固定の経験値バーカラーを使用）
              SizedBox(
                width: 220,
                child: Column(
                  children: [
                    LinearProgressIndicator(
                      value: expProgress,
                      minHeight: 10,
                      borderRadius: BorderRadius.circular(8),
                      color: AppColors.expBar,
                      backgroundColor: AppColors.expBar.withValues(alpha: 0.18),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      "EXP ${petState.exp} / $requiredExp",
                      style: textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),
              // 今日の食事
              const MealCard(),

              const SizedBox(height: 16),
              // 体重
              const StatCard(
                title: "今日の体重",
                value: "68.4 kg",
              ),

              const SizedBox(height: 12),

              // 歩数
              const StatCard(
                title: "今日の歩数",
                value: "8,120 歩",
              ),

              const SizedBox(height: 12),

              // 睡眠
              const StatCard(
                title: "睡眠",
                value: "7時間15分",
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// キャラの上に表示するセリフ吹き出し。
class _SpeechBubble extends StatelessWidget {
  final String text;

  const _SpeechBubble({required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final borderColor = colorScheme.outlineVariant.withValues(alpha: 0.8);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          key: const Key('pet_speech_bubble'),
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.cardSurface,
            borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
            border: Border.all(color: borderColor),
            boxShadow: [
              BoxShadow(
                color: colorScheme.shadow.withValues(alpha: 0.06),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        // 吹き出し下部の三角しっぽ（キャラの方向を指す）
        CustomPaint(
          size: const Size(16, 8),
          painter: _SpeechTailPainter(
            fillColor: AppColors.cardSurface,
            borderColor: borderColor,
          ),
        ),
      ],
    );
  }
}

class _SpeechTailPainter extends CustomPainter {
  final Color fillColor;
  final Color borderColor;

  const _SpeechTailPainter({
    required this.fillColor,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final fillPath = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0)
      ..close();

    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;
    canvas.drawPath(fillPath, fillPaint);

    // 上辺は吹き出し本体とつながるため、左右の斜辺だけ枠線を引く
    final borderPath = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0);
    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawPath(borderPath, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _SpeechTailPainter oldDelegate) {
    return oldDelegate.fillColor != fillColor ||
        oldDelegate.borderColor != borderColor;
  }
}

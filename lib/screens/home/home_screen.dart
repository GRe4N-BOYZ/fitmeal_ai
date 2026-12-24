import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/meal.dart';
import '../../models/pet.dart';
import '../../services/pet_growth.dart';
import '../../services/pet_storage.dart';
import '../../widgets/meal_card.dart';
import '../../widgets/stat_card.dart';

class HomeScreen extends StatefulWidget {
  // テストから基準日を固定できるようにする任意パラメータ（通常時は現在日を使用）
  final DateTime? initialDate;

  const HomeScreen({
    super.key,
    this.initialDate,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final PetStorage petStorage = PetStorage();
  PetState petState = const PetState();

  DateTime get _today => dateOnly(widget.initialDate ?? DateTime.now());

  @override
  void initState() {
    super.initState();
    _loadPetState();
  }

  Future<void> _loadPetState() async {
    final loaded = await petStorage.loadPetState();
    // 起動時・ホーム表示時に空いた日数分の衰退を反映する。
    // ここで保存まで上書きすると同日に何度もホームを開いたときに二重衰退するため、
    // 表示上の計算のみ行い、実際の保存更新は食事記録時にまとめて行う。
    final decayed = applyDecay(loaded, _today);

    if (!mounted) {
      return;
    }

    setState(() {
      petState = decayed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    final requiredExp = expToNextLevel(petState.level);
    final expProgress = (petState.exp / requiredExp).clamp(0.0, 1.0);

    return Scaffold(
      appBar: AppBar(
        title: const Text("FitMeal AI"),
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              // キャラクター（プレースホルダ）
              CircleAvatar(
                radius: 45,
                backgroundColor: colorScheme.primaryContainer,
                child: Text(
                  "🐣",
                  style: textTheme.displaySmall,
                ),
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

              const SizedBox(height: 10),
              // メッセージ
              Text(
                "今日も健康を育てよ！",
                style: textTheme.bodyMedium,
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

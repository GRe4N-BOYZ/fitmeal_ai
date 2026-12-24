import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../models/pet.dart';

/// レベルに応じたキャラの成長段階。
///
/// - [baby]: Lv.1〜2（たまご・ひよこ相当の誕生期）
/// - [juvenile]: Lv.3〜5（特徴が出始める幼体）
/// - [adult]: Lv.6以上（成長タイプの個性が完成した成体）
enum PetGrowthStage {
  baby,
  juvenile,
  adult,
}

/// キャラのコンディション（状態リアクション）。
///
/// 記録の空き日数に応じて、補助表示の絵文字と待機アニメーションの勢いを変える。
enum PetMood {
  /// 通常（今日記録済み、または初回開始直後）
  energetic('元気', '✨'),

  /// 最終記録から1日経過（今日はまだ記録がなく、おなかが空いている）
  hungry('おなかすいた', '🍽️'),

  /// 最終記録から2日以上経過（衰退中）
  gloomy('しょんぼり', '💧');

  final String label;
  final String badgeEmoji;

  const PetMood(this.label, this.badgeEmoji);
}

/// レベルから成長段階（3段階）を返す純粋関数。
PetGrowthStage resolvePetGrowthStage(int level) {
  if (level <= 2) {
    return PetGrowthStage.baby;
  }
  if (level <= 5) {
    return PetGrowthStage.juvenile;
  }
  return PetGrowthStage.adult;
}

/// 最終記録日と基準日からキャラのコンディションを返す純粋関数。
///
/// - 未記録（初回）または当日記録済み → [PetMood.energetic]
/// - 最終記録から1日経過 → [PetMood.hungry]
/// - 最終記録から2日以上経過（pet_growth.dart の衰退条件と同じ） → [PetMood.gloomy]
PetMood resolvePetMood(PetState state, DateTime today) {
  if (state.lastRecordDate == null) {
    return PetMood.energetic;
  }

  final fromUtc = DateTime.utc(
    state.lastRecordDate!.year,
    state.lastRecordDate!.month,
    state.lastRecordDate!.day,
  );
  final toUtc = DateTime.utc(today.year, today.month, today.day);
  final elapsedDays = toUtc.difference(fromUtc).inDays;

  if (elapsedDays >= 2) {
    return PetMood.gloomy;
  }
  if (elapsedDays >= 1) {
    return PetMood.hungry;
  }
  return PetMood.energetic;
}

/// 成長タイプ × 成長段階からキャラの絵文字を返す唯一の集約ポイント。
///
/// 将来イラスト素材（PNG/SVG等）へ差し替える際は、この関数と [_PetVisual] を
/// 画像アセット参照に置き換えるだけで画面側やアニメーション側を変更せずに移行できる。
///
/// 絵文字の選定理由:
/// - バランス型（ひよこ→調和の鳥ライン）:
///   - Lv.1-2 `🐣`: 殻から生まれたて。初期状態のデフォルト（Lv.1・バランス型）として親しみやすい
///   - Lv.3-5 `🐥`: 前を向いて元気に歩き出した幼体
///   - Lv.6+  `🦉`: 知恵と調和の象徴であるフクロウ。安定したバランス型の完成形
/// - 筋肉型（パワー系アニマル進化ライン）:
///   - Lv.1-2 `🐻`: 丸みがありつつ力持ちの素質を秘めた子グマ
///   - Lv.3-5 `🐯`: 引き締まった体つきで鍛え始めたトラ
///   - Lv.6+  `🦁`: 百獣の王ライオン。頼もしい筋肉型の成体
/// - スタミナ型（持久・俊敏アニマル進化ライン）:
///   - Lv.1-2 `🐰`: 軽快にぴょんぴょん跳ねるウサギ
///   - Lv.3-5 `🦊`: 軽やかに駆け回るキツネ
///   - Lv.6+  `🐎`: 長距離を走り抜く持久力の象徴・ウマ
String resolvePetEmoji(GrowthType growthType, PetGrowthStage stage) {
  switch (growthType) {
    case GrowthType.muscle:
      switch (stage) {
        case PetGrowthStage.baby:
          return '🐻';
        case PetGrowthStage.juvenile:
          return '🐯';
        case PetGrowthStage.adult:
          return '🦁';
      }
    case GrowthType.stamina:
      switch (stage) {
        case PetGrowthStage.baby:
          return '🐰';
        case PetGrowthStage.juvenile:
          return '🦊';
        case PetGrowthStage.adult:
          return '🐎';
      }
    case GrowthType.balance:
      switch (stage) {
        case PetGrowthStage.baby:
          return '🐣';
        case PetGrowthStage.juvenile:
          return '🐥';
        case PetGrowthStage.adult:
          return '🦉';
      }
  }
}

/// 育成キャラの表示ウィジェット。
///
/// - 成長タイプとレベル段階に応じて見た目が変わる
/// - コンディション（元気 / 空腹 / しょんぼり）に応じて補助バッジと揺れの勢いが変わる
/// - 待機中はゆっくり上下に揺れ、タップで跳ね、レベルアップ時は大きく跳ねる
class PetCharacter extends StatefulWidget {
  final GrowthType growthType;
  final int level;
  final PetMood mood;

  /// レベルアップ演出を再生するためのトリガー値。
  /// 値が前回より増えたとき（または初期値が 1 以上のとき）に大きく跳ねる演出を再生する。
  final int levelUpTrigger;

  /// キャラがタップされたときの任意コールバック。
  final VoidCallback? onTap;

  const PetCharacter({
    super.key,
    required this.growthType,
    required this.level,
    this.mood = PetMood.energetic,
    this.levelUpTrigger = 0,
    this.onTap,
  });

  /// タップ時のジャンプ高さ（論理ピクセル）
  static const double tapJumpHeight = 18.0;

  /// レベルアップ時のジャンプ高さ（論理ピクセル）
  static const double levelUpJumpHeight = 36.0;

  @override
  State<PetCharacter> createState() => _PetCharacterState();
}

class _PetCharacterState extends State<PetCharacter>
    with TickerProviderStateMixin {
  late final AnimationController _idleController;
  late final Animation<double> _idleCurve;
  late final AnimationController _jumpController;

  bool _isLevelUpJump = false;

  @override
  void initState() {
    super.initState();

    _idleController = AnimationController(
      vsync: this,
      duration: _idleDurationFor(widget.mood),
    );
    _idleCurve = CurvedAnimation(
      parent: _idleController,
      curve: Curves.easeInOut,
    );

    _jumpController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );

    if (widget.levelUpTrigger > 0) {
      _playLevelUpJump();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncIdleAnimation();
  }

  @override
  void didUpdateWidget(covariant PetCharacter oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.mood != widget.mood) {
      _idleController.duration = _idleDurationFor(widget.mood);
      _syncIdleAnimation(restart: true);
    }

    if (widget.levelUpTrigger > oldWidget.levelUpTrigger) {
      _playLevelUpJump();
    }
  }

  @override
  void dispose() {
    _idleController.dispose();
    _jumpController.dispose();
    super.dispose();
  }

  void _syncIdleAnimation({bool restart = false}) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _idleController.stop();
      return;
    }

    if (restart || !_idleController.isAnimating) {
      _idleController.repeat(reverse: true);
    }
  }

  /// コンディション別の待機アニメーション周期。
  /// 元気なほど軽快に、しょんぼり時はゆっくり動かす。
  Duration _idleDurationFor(PetMood mood) {
    switch (mood) {
      case PetMood.energetic:
        return const Duration(milliseconds: 1400);
      case PetMood.hungry:
        return const Duration(milliseconds: 2200);
      case PetMood.gloomy:
        return const Duration(milliseconds: 3000);
    }
  }

  /// コンディション別の待機アニメーション上下幅（論理ピクセル）。
  double _idleAmplitudeFor(PetMood mood) {
    switch (mood) {
      case PetMood.energetic:
        return 6.0;
      case PetMood.hungry:
        return 3.5;
      case PetMood.gloomy:
        return 1.5;
    }
  }

  void _handleTap() {
    _playTapJump();
    widget.onTap?.call();
  }

  void _playTapJump() {
    setState(() {
      _isLevelUpJump = false;
    });
    _jumpController.duration = const Duration(milliseconds: 380);
    _jumpController.forward(from: 0);
  }

  void _playLevelUpJump() {
    setState(() {
      _isLevelUpJump = true;
    });
    _jumpController.duration = const Duration(milliseconds: 700);
    _jumpController.forward(from: 0);
  }

  Color _avatarBackgroundColor(ColorScheme colorScheme) {
    switch (widget.mood) {
      case PetMood.energetic:
        return colorScheme.primaryContainer;
      case PetMood.hungry:
        return AppColors.fat.withValues(alpha: 0.18);
      case PetMood.gloomy:
        return colorScheme.surfaceContainerHighest;
    }
  }

  Color _moodPillBackgroundColor(ColorScheme colorScheme) {
    switch (widget.mood) {
      case PetMood.energetic:
        return AppColors.expBar.withValues(alpha: 0.16);
      case PetMood.hungry:
        return AppColors.fat.withValues(alpha: 0.16);
      case PetMood.gloomy:
        return colorScheme.surfaceContainerHighest;
    }
  }

  Color _moodPillTextColor(ColorScheme colorScheme) {
    switch (widget.mood) {
      case PetMood.energetic:
        return colorScheme.onSurface;
      case PetMood.hungry:
        return colorScheme.onSurface;
      case PetMood.gloomy:
        return colorScheme.onSurfaceVariant;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final stage = resolvePetGrowthStage(widget.level);

    return Semantics(
      button: true,
      label: '${widget.growthType.label}のキャラ Lv.${widget.level} ${widget.mood.label}',
      child: GestureDetector(
        key: const Key('pet_character_tap_target'),
        onTap: _handleTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 148,
              height: 138,
              child: AnimatedBuilder(
                animation: Listenable.merge([_idleController, _jumpController]),
                builder: (context, child) {
                  // 待機中のゆっくりした上下揺れ（-amplitude〜+amplitude）
                  final idleAmplitude = _idleAmplitudeFor(widget.mood);
                  final idleOffsetY =
                      (0.5 - _idleCurve.value) * 2.0 * idleAmplitude;

                  // タップ・レベルアップ時の放物線ジャンプ（上方向がマイナス）
                  final jumpProgress = _jumpController.value;
                  final jumpArc = math.sin(jumpProgress * math.pi);
                  final jumpHeight = _isLevelUpJump
                      ? PetCharacter.levelUpJumpHeight
                      : PetCharacter.tapJumpHeight;
                  final jumpOffsetY = -jumpArc * jumpHeight;

                  final totalOffsetY = idleOffsetY + jumpOffsetY;

                  // ジャンプの頂点に向けて軽く拡大し、弾む印象を出す
                  final scaleBoost = _isLevelUpJump ? 0.20 : 0.10;
                  final scale = 1.0 + jumpArc * scaleBoost;

                  // キャラが高く跳ねるほど足元の影を小さく薄くする
                  final liftRatio =
                      (-totalOffsetY / PetCharacter.levelUpJumpHeight)
                          .clamp(0.0, 1.0);
                  final shadowScale = 1.0 - liftRatio * 0.35;

                  return Stack(
                    alignment: Alignment.bottomCenter,
                    clipBehavior: Clip.none,
                    children: [
                      // 足元の柔らかい影
                      Positioned(
                        bottom: 4,
                        child: Transform.scale(
                          scale: shadowScale,
                          child: Container(
                            width: 68,
                            height: 12,
                            decoration: BoxDecoration(
                              color: colorScheme.shadow.withValues(
                                alpha: 0.10 * (1.0 - liftRatio * 0.4),
                              ),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                      ),

                      // レベルアップ演出中のバッジ表示
                      if (_isLevelUpJump && _jumpController.isAnimating)
                        Positioned(
                          top: 0,
                          child: Container(
                            key: const Key('pet_level_up_badge'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.primary,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'LEVEL UP! ✨',
                              style: textTheme.labelMedium?.copyWith(
                                color: colorScheme.onPrimary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),

                      // キャラ本体（待機揺れ + ジャンプ）
                      Positioned(
                        bottom: 14,
                        child: Transform.translate(
                          key: const Key('pet_character_motion'),
                          offset: Offset(0, totalOffsetY),
                          child: Transform.scale(
                            scale: scale,
                            child: child,
                          ),
                        ),
                      ),
                    ],
                  );
                },
                child: _buildCharacterBody(colorScheme, stage),
              ),
            ),

            const SizedBox(height: 6),

            // 現在のコンディションラベル
            Container(
              key: const Key('pet_mood_pill'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: _moodPillBackgroundColor(colorScheme),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${widget.mood.badgeEmoji} ${widget.mood.label}',
                style: textTheme.labelMedium?.copyWith(
                  color: _moodPillTextColor(colorScheme),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCharacterBody(ColorScheme colorScheme, PetGrowthStage stage) {
    final isGloomy = widget.mood == PetMood.gloomy;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Opacity(
          opacity: isGloomy ? 0.85 : 1.0,
          child: Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              color: _avatarBackgroundColor(colorScheme),
              shape: BoxShape.circle,
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                width: 1.5,
              ),
            ),
            alignment: Alignment.center,
            child: _PetVisual(
              growthType: widget.growthType,
              stage: stage,
            ),
          ),
        ),
        // 右上にコンディション補助絵文字バッジを配置
        Positioned(
          right: -2,
          top: -2,
          child: Container(
            key: const Key('pet_mood_badge'),
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: AppColors.cardSurface,
              shape: BoxShape.circle,
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.7),
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              widget.mood.badgeEmoji,
              style: const TextStyle(fontSize: 15),
            ),
          ),
        ),
      ],
    );
  }
}

/// キャラの見た目だけを担う差し替え可能ウィジェット。
///
/// 現在は [resolvePetEmoji] の絵文字を描画する。
/// 将来イラストに差し替える場合は、このクラス内部を `Image.asset(...)` 等へ
/// 変更するだけで、アニメーション・リアクション・画面レイアウトを維持できる。
class _PetVisual extends StatelessWidget {
  final GrowthType growthType;
  final PetGrowthStage stage;

  const _PetVisual({
    required this.growthType,
    required this.stage,
  });

  @override
  Widget build(BuildContext context) {
    final emoji = resolvePetEmoji(growthType, stage);

    return Text(
      emoji,
      key: const Key('pet_character_emoji'),
      style: const TextStyle(fontSize: 48, height: 1.1),
    );
  }
}

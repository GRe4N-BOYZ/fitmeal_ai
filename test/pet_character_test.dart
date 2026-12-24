import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/core/theme.dart';
import 'package:fitmeal_ai/models/pet.dart';
import 'package:fitmeal_ai/widgets/pet_character.dart';

double _currentMotionOffsetY(WidgetTester tester) {
  final transform = tester.widget<Transform>(
    find.byKey(const Key('pet_character_motion')),
  );
  return transform.transform.getTranslation().y;
}

void main() {
  group('resolvePetGrowthStage と resolvePetEmoji', () {
    test('レベルに応じて3段階（Lv.1-2 / Lv.3-5 / Lv.6+）に分類される', () {
      expect(resolvePetGrowthStage(1), PetGrowthStage.baby);
      expect(resolvePetGrowthStage(2), PetGrowthStage.baby);
      expect(resolvePetGrowthStage(3), PetGrowthStage.juvenile);
      expect(resolvePetGrowthStage(5), PetGrowthStage.juvenile);
      expect(resolvePetGrowthStage(6), PetGrowthStage.adult);
      expect(resolvePetGrowthStage(12), PetGrowthStage.adult);
    });

    test('成長タイプ3種 × 成長段階3種の全9通りで異なる絵文字が返る', () {
      final emojis = <String>{};
      for (final type in GrowthType.values) {
        for (final stage in PetGrowthStage.values) {
          emojis.add(resolvePetEmoji(type, stage));
        }
      }
      expect(emojis.length, 9);
    });
  });

  group('resolvePetMood', () {
    test('未記録および当日記録済みは元気、1日空きは空腹、2日以上空きはしょんぼり', () {
      final today = DateTime(2026, 4, 15);

      expect(resolvePetMood(const PetState(), today), PetMood.energetic);
      expect(
        resolvePetMood(PetState(lastRecordDate: DateTime(2026, 4, 15)), today),
        PetMood.energetic,
      );
      expect(
        resolvePetMood(PetState(lastRecordDate: DateTime(2026, 4, 14)), today),
        PetMood.hungry,
      );
      expect(
        resolvePetMood(PetState(lastRecordDate: DateTime(2026, 4, 13)), today),
        PetMood.gloomy,
      );
    });
  });

  group('PetCharacter ウィジェット', () {
    testWidgets('成長タイプとレベル段階に応じて表示絵文字が切り替わる', (
      WidgetTester tester,
    ) async {
      // Lv.1 バランス型 -> 🐣
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: Center(
              child: PetCharacter(
                growthType: GrowthType.balance,
                level: 1,
              ),
            ),
          ),
        ),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('pet_character_emoji'))).data,
        resolvePetEmoji(GrowthType.balance, PetGrowthStage.baby),
      );

      // Lv.4 筋肉型 -> 🐯
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: Center(
              child: PetCharacter(
                growthType: GrowthType.muscle,
                level: 4,
              ),
            ),
          ),
        ),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('pet_character_emoji'))).data,
        resolvePetEmoji(GrowthType.muscle, PetGrowthStage.juvenile),
      );

      // Lv.7 スタミナ型 -> 🐎
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: Center(
              child: PetCharacter(
                growthType: GrowthType.stamina,
                level: 7,
              ),
            ),
          ),
        ),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('pet_character_emoji'))).data,
        resolvePetEmoji(GrowthType.stamina, PetGrowthStage.adult),
      );
    });

    testWidgets('コンディションに応じて補助表示とラベルが変わる', (
      WidgetTester tester,
    ) async {
      for (final mood in PetMood.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Center(
                child: PetCharacter(
                  growthType: GrowthType.balance,
                  level: 2,
                  mood: mood,
                ),
              ),
            ),
          ),
        );

        expect(find.text('${mood.badgeEmoji} ${mood.label}'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('pet_mood_badge')),
            matching: find.text(mood.badgeEmoji),
          ),
          findsOneWidget,
        );
      }
    });

    testWidgets('待機アニメーションで時間経過とともに上下に揺れる', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: Center(
              child: PetCharacter(
                growthType: GrowthType.balance,
                level: 1,
                mood: PetMood.energetic,
              ),
            ),
          ),
        ),
      );

      final initialY = _currentMotionOffsetY(tester);
      await tester.pump(const Duration(milliseconds: 700));
      final midY = _currentMotionOffsetY(tester);

      expect(midY, isNot(closeTo(initialY, 0.5)));

      // コンディションが「しょんぼり」になると揺れの振幅が小さくなる
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: Center(
              child: PetCharacter(
                growthType: GrowthType.balance,
                level: 1,
                mood: PetMood.gloomy,
              ),
            ),
          ),
        ),
      );
      final gloomyInitialY = _currentMotionOffsetY(tester);
      expect(gloomyInitialY.abs(), lessThan(initialY.abs()));
    });

    testWidgets('タップで跳ね、レベルアップ演出ではさらに大きく跳ねる', (
      WidgetTester tester,
    ) async {
      var tapped = false;

      // 待機揺れを止めてジャンプ量だけを正確に比較する
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Center(
                child: PetCharacter(
                  growthType: GrowthType.muscle,
                  level: 2,
                  onTap: () => tapped = true,
                ),
              ),
            ),
          ),
        ),
      );

      // タップで跳ねる（380ms の中間 190ms 付近で上方向（マイナス）に最大移動）
      await tester.tap(find.byKey(const Key('pet_character_tap_target')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 190));
      final tapPeakY = _currentMotionOffsetY(tester);

      expect(tapped, isTrue);
      expect(tapPeakY, lessThan(-10.0));

      // タップジャンプ完了まで進める
      await tester.pump(const Duration(milliseconds: 250));

      // レベルアップトリガーを増やすと、タップ時より大きく跳ねて LEVEL UP! バッジが出る
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(
              body: Center(
                child: PetCharacter(
                  growthType: GrowthType.muscle,
                  level: 3,
                  levelUpTrigger: 1,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final levelUpPeakY = _currentMotionOffsetY(tester);

      expect(find.byKey(const Key('pet_level_up_badge')), findsOneWidget);
      expect(find.byKey(const Key('pet_level_up_particles')), findsOneWidget);
      expect(levelUpPeakY, lessThan(tapPeakY));
    });

    testWidgets('キャラ背景の円にグラデーションが適用されている', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: Center(
              child: PetCharacter(
                growthType: GrowthType.balance,
                level: 2,
                mood: PetMood.energetic,
              ),
            ),
          ),
        ),
      );

      final avatar = tester.widget<Container>(
        find.byKey(const Key('pet_avatar_circle')),
      );
      final decoration = avatar.decoration as BoxDecoration;
      expect(decoration.shape, BoxShape.circle);
      expect(decoration.gradient, isNotNull);
    });
  });
}

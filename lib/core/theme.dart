import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// アプリ全体で共有する固定カラー定義。
///
/// 画面ごとに色コードが散らばらないよう、基調色・背景色・栄養素カラー・
/// 育成バー色を一元管理する。
class AppColors {
  AppColors._();

  /// アプリのシードカラー（温かみのあるポップなオレンジ）。
  /// 食事の美味しさ・育成ゲームの明るさ・継続の前向きさを表現する。
  static const Color seed = Color(0xFFFF8A3D);

  /// 画面背景色（白に近い、ほんのり温かみのあるオフホワイト）。
  /// 純白のカードとのコントラストを柔らかく保ち、圧迫感を抑える。
  static const Color background = Color(0xFFFFFBF7);

  /// カード・入力欄のサーフェス色（純白）。
  static const Color cardSurface = Colors.white;

  /// タンパク質（P）の固定カラー（コーラルレッド）。
  /// 肉・魚などの主要タンパク源を連想させ、白背景でも視認性が高い暖色。
  static const Color protein = Color(0xFFE85D75);

  /// 脂質（F）の固定カラー（ハニーアンバー）。
  /// オイルやナッツ類を連想させつつ、純黄色より明度を抑えて文字・ドットを読みやすくした色。
  static const Color fat = Color(0xFFF5A623);

  /// 炭水化物（C）の固定カラー（スカイブルー）。
  /// 活動エネルギー源を爽やかに表現し、暖色系のP・F・カロリーと一目で区別できる寒色。
  static const Color carbs = Color(0xFF3B9EFF);

  /// カロリーの固定カラー（ビビッドオレンジ）。
  /// 熱量・エネルギーを直感的に連想させ、シードカラーと調和しながら主役の数値を引き立てる。
  static const Color calories = Color(0xFFFF7A2F);

  /// 経験値バーの固定カラー（フレッシュグリーン）。
  /// キャラクターの「育つ・伸びる」イメージを表現し、オレンジ基調の画面で進捗が目立つ色。
  static const Color expBar = Color(0xFF4CC36C);
}

/// FitMeal AI 全体のテーマ基盤（ライトテーマのみ）。
///
/// 色・角丸・タイポグラフィ・主要コンポーネントのスタイルをここに集約し、
/// 各画面は `Theme.of(context)` を参照するだけで統一された見た目になるようにする。
class AppTheme {
  AppTheme._();

  /// カードの角丸半径（丸みのあるポップな印象を作る）
  static const double cardRadius = 20;

  /// ボタン・入力欄の角丸半径
  static const double buttonRadius = 16;

  static ThemeData get lightTheme {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: AppColors.seed,
      brightness: Brightness.light,
    );

    // 背景はオフホワイト、カード面は純白にして情報のまとまりを分かりやすくする
    final colorScheme = baseScheme.copyWith(
      surface: AppColors.background,
      surfaceContainerLow: AppColors.cardSurface,
    );

    // google_fonts で実行時に Noto Sans JP を取得し、各 fontWeight に対応する
    // バリアント（400/600/700/800 等）を TextTheme 全体へ適用する（中国語字形への
    // フォールバック防止と太字の確実な反映のため）
    final textTheme = GoogleFonts.notoSansJpTextTheme(
      _buildTextTheme(colorScheme),
    );
    final defaultFontFamily = GoogleFonts.notoSansJp().fontFamily;
    final borderRadius = BorderRadius.circular(buttonRadius);

    return ThemeData(
      useMaterial3: true,
      // TextTheme を経由しない TextStyle や primaryTextTheme にも Noto Sans JP を適用する
      fontFamily: defaultFontFamily,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.background,
      textTheme: textTheme,

      // AppBar: 背景となじむフラットな構成で、タイトルを中央揃えに統一
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: true,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          color: colorScheme.onSurface,
        ),
      ),

      // Card: 純白 + 柔らかい影 + 薄い境界線 + 角丸20
      cardTheme: CardThemeData(
        color: AppColors.cardSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 1.5,
        shadowColor: const Color(0x14000000),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
      ),

      // NavigationBar: 白背景にオレンジ系の柔らかいインジケーター
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.cardSurface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: colorScheme.primaryContainer,
        elevation: 2,
        shadowColor: const Color(0x1A000000),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return GoogleFonts.notoSansJp(
            textStyle: textTheme.labelMedium,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: isSelected
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
          );
        }),
      ),

      // FilledButton: 角丸16・押しやすい縦余白
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: borderRadius),
          textStyle: textTheme.labelLarge,
        ),
      ),

      // OutlinedButton / TextButton も角丸16でボタン全体の形を統一
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: borderRadius),
          side: BorderSide(color: colorScheme.outline),
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: borderRadius),
          textStyle: textTheme.labelLarge,
        ),
      ),

      // TextField / DropdownButtonFormField 共通の入力欄テーマ
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.cardSurface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: borderRadius,
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: borderRadius,
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: borderRadius,
          borderSide: BorderSide(color: colorScheme.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: borderRadius,
          borderSide: BorderSide(color: colorScheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: borderRadius,
          borderSide: BorderSide(color: colorScheme.error, width: 2),
        ),
      ),

      // ActionChip / ChoiceChip も丸みのあるトーンに揃える。
      // textTheme.labelMedium は color 未指定のため、未選択時（白背景）は濃い文字色、
      // 選択時（primaryContainer 背景）は対になる文字色を明示し、白地に白文字になる不具合を防ぐ。
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.cardSurface,
        selectedColor: colorScheme.primaryContainer,
        secondarySelectedColor: colorScheme.primaryContainer,
        checkmarkColor: colorScheme.onPrimaryContainer,
        iconTheme: IconThemeData(
          color: colorScheme.onSurfaceVariant,
          size: 18,
        ),
        side: BorderSide(color: colorScheme.outlineVariant),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        labelStyle: textTheme.labelMedium?.copyWith(
          color: colorScheme.onSurface,
        ),
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(
          color: colorScheme.onPrimaryContainer,
        ),
      ),

      dividerTheme: DividerThemeData(
        color: colorScheme.outlineVariant.withValues(alpha: 0.6),
      ),
    );
  }

  /// タイポグラフィの階層定義。
  ///
  /// - 数値強調（大）: `headlineMedium`（レベルなど最も目立たせる数値）
  /// - 数値強調（中）: `headlineSmall`（カロリー・体重・歩数などの主要数値）
  /// - 見出し（大）: `titleLarge`（AppBar・カードの大見出し）
  /// - 見出し（中）: `titleMedium`（セクション見出し・入力フォーム項目名）
  /// - 見出し（小）: `titleSmall`（カード内の小見出し・強調ラベル）
  /// - 本文: `bodyLarge` / `bodyMedium`
  /// - 補足・注釈: `bodySmall` / `labelSmall`
  static TextTheme _buildTextTheme(ColorScheme colorScheme) {
    return TextTheme(
      headlineMedium: TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w800,
        height: 1.2,
        color: colorScheme.onSurface,
      ),
      headlineSmall: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.bold,
        height: 1.25,
        color: colorScheme.onSurface,
      ),
      titleLarge: TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.bold,
        height: 1.3,
        color: colorScheme.onSurface,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.bold,
        height: 1.35,
        color: colorScheme.onSurface,
      ),
      titleSmall: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.bold,
        height: 1.35,
        color: colorScheme.onSurface,
      ),
      bodyLarge: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.normal,
        height: 1.5,
        color: colorScheme.onSurface,
      ),
      bodyMedium: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.normal,
        height: 1.5,
        color: colorScheme.onSurface,
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.normal,
        height: 1.4,
        color: colorScheme.onSurfaceVariant,
      ),
      // ボタンやチップは各コンポーネント側で前景色を制御するため color を固定しない
      labelLarge: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.bold,
      ),
      labelMedium: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      labelSmall: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.normal,
        height: 1.4,
        color: colorScheme.onSurfaceVariant,
      ),
    );
  }
}

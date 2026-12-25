import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/core/theme.dart';
import 'package:fitmeal_ai/screens/settings/settings_screen.dart';
import 'package:fitmeal_ai/services/gemini_settings_storage.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('設定画面でGemini APIキーを端末内へ保存・表示切替・削除できる', (
    WidgetTester tester,
  ) async {
    final storage = GeminiSettingsStorage();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: SettingsScreen(geminiSettingsStorage: storage),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('設定'), findsOneWidget);
    expect(find.text('未設定'), findsOneWidget);
    expect(find.byKey(const Key('clear_gemini_api_key_button')), findsNothing);

    // 初期状態はマスク表示
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('gemini_api_key_field')))
          .obscureText,
      isTrue,
    );

    // 表示トグルでマスク解除できる
    await tester.tap(
      find.byKey(const Key('toggle_gemini_api_key_visibility')),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('gemini_api_key_field')))
          .obscureText,
      isFalse,
    );

    // APIキーを入力して保存する（テスト用ダミー値）
    await tester.enterText(
      find.byKey(const Key('gemini_api_key_field')),
      'placeholder-local-only-value',
    );
    await tester.tap(find.byKey(const Key('save_gemini_api_key_button')));
    await tester.pumpAndSettle();

    expect(find.text('設定済み'), findsOneWidget);
    expect(
      find.byKey(const Key('clear_gemini_api_key_button')),
      findsOneWidget,
    );
    expect(await storage.loadApiKey(), 'placeholder-local-only-value');

    // 削除ボタンで端末内から消去できる
    await tester.tap(find.byKey(const Key('clear_gemini_api_key_button')));
    await tester.pumpAndSettle();

    expect(find.text('未設定'), findsOneWidget);
    expect(await storage.loadApiKey(), isNull);
  });
}

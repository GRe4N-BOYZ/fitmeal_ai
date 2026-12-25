import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'screens/main_screen.dart';
import 'core/theme.dart';

void main() {
  runApp(const FitmealAI());
}

class FitmealAI extends StatelessWidget {
  const FitmealAI({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'FitMeal AI',
      // 日本語ロケールを明示し、システム標準UIと漢字の字形解決を日本語に揃える
      locale: const Locale('ja'),
      supportedLocales: const [Locale('ja')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.lightTheme,
      home: const MainScreen(),
    );
  }
}
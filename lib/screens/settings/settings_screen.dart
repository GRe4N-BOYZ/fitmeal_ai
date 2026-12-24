import 'package:flutter/material.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text("設定"),
      ),
      body: Center(
        child: Text(
          "設定画面",
          style: textTheme.headlineSmall,
        ),
      ),
    );
  }
}
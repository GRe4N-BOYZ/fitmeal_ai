import 'package:flutter/material.dart';

class GraphScreen extends StatelessWidget {
  const GraphScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text("グラフ"),
      ),
      body: Center(
        child: Text(
          "グラフ画面",
          style: textTheme.headlineSmall,
        ),
      ),
    );
  }
}
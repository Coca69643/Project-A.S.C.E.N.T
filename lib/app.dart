// Project A.S.C.E.N.T — widget raiz do app.
library;

import 'package:flutter/material.dart';

import 'package:project_ascent/ui/game_page.dart';

final class AscentApp extends StatelessWidget {
  const AscentApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Project A.S.C.E.N.T',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF62E8DC),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const GamePage(),
    );
  }
}

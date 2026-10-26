import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/home/home_map_screen.dart';

void main() {
  runApp(const ProviderScope(child: SanpoApp()));
}

class SanpoApp extends StatelessWidget {
  const SanpoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'sanpo+',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF43A047)),
      ),
      home: const HomeMapScreen(),
    );
  }
}

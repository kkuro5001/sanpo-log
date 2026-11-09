import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/shell/app_shell.dart';

void main() {
  // Android の記録用の裏の処理(features/tracks/background_recording.dart)から、
  // 保存した点の数などを受け取るための口を開いておく。
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    FlutterForegroundTask.initCommunicationPort();
  }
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
      home: const AppShell(),
    );
  }
}

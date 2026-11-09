/// 振り返り画面。歩いた軌跡を見返すための画面。
///
/// 軌跡の記録(features.md 2-1)がまだないため、現時点では「記録がない」状態だけを表示する。
/// 記録を実装したら、一日の軌跡を時間のグラデーションで描く地図と、立ち寄った場所の一覧に置き換える
/// (docs/spec/screens.md の「振り返り画面」)。
///
/// 画面下のタブ(AppShell)から開く。
library;

import 'package:flutter/material.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('振り返り')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.route_outlined,
                size: 64,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: 16),
              Text('まだ記録がありません', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(
                '散歩の軌跡を記録できるようになると、\nここで歩いた道と立ち寄った場所を見返せます。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

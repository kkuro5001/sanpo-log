/// アプリの外枠。画面下のタブ(NavigationBar)で「地図」と「振り返り」を切り替える。
///
/// 各タブの画面は IndexedStack で保持し、切り替えても作り直さない。
/// 地図の表示位置・提案一覧シートの高さ・現在地の購読を、タブを戻ったときにそのまま残すため。
/// 常に記録していて記録中の軌跡に点が増え続けるので(ADR 0026)、「振り返り」タブに切り替えるたびに
/// 振り返りのデータを読み直す。
///
/// 起動直後は地図タブを出す(docs/spec/screens.md)。main.dart の MaterialApp.home に置いて使う。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../history/history_providers.dart';
import '../history/history_screen.dart';
import '../home/home_map_screen.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  static const _historyIndex = 1;

  static const _navigationBarHeight = 64.0;

  var _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [HomeMapScreen(), HistoryScreen()],
      ),
      bottomNavigationBar: NavigationBar(
        // 既定の 80px だと地図と提案一覧シートが狭くなるため縮める。
        // アイコンとラベルが収まり、タップしやすさ(48px 以上)を保てる高さ。
        height: _navigationBarHeight,
        selectedIndex: _index,
        onDestinationSelected: (i) {
          if (i == _historyIndex && _index != _historyIndex) {
            ref
              ..invalidate(trackSummariesProvider)
              ..invalidate(rangePointsProvider);
          }
          setState(() => _index = i);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.map_outlined),
            selectedIcon: Icon(Icons.map),
            label: '地図',
          ),
          NavigationDestination(
            icon: Icon(Icons.route_outlined),
            selectedIcon: Icon(Icons.route),
            label: '振り返り',
          ),
        ],
      ),
    );
  }
}

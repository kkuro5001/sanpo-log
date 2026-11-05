# week05

開発 5 週目の作業メモ。

## 2026-11-05

### やったこと
- 画面下にタブ(「地図」「振り返り」)を付け、画面を切り替えられるようにした(`app/lib/features/shell/app_shell.dart`、[ADR 0010](../adr/0010-bottom-tab-navigation.md))
- 振り返り画面の枠を作った(`app/lib/features/history/history_screen.dart`)。軌跡の記録がまだないため、「まだ記録がありません」という表示だけを出す
- タブの切り替えのウィジェットテストを追加した(`app/test/app_shell_test.dart`)
- 起動の確認: Docker Desktop が止まっていたので起動し、DB(スポット 595 件)・API(8081)・Web 版(8787)を起動した

### わかったこと・ハマったこと
- `IndexedStack` の裏にあるタブの画面は、テストの `find` に引っかからない(既定で画面外の要素を飛ばすため)。そのため「振り返りに切り替えたら地図側の見出しが見えない」という確かめ方ができた
- 下部タブを付けると、提案一覧シートに使える高さが減る。`NavigationBar` の既定の高さ 80px は地図には大きすぎたため 64px にした。低い画面でシートが崩れる問題は起きやすくなった
- バックグラウンドで動かしていた `flutter run` を止めても、子プロセスの dart(`flutter_tools`)が残って 8787 番を使い続けることがある。再起動前に `Get-NetTCPConnection -LocalPort 8787` で確認する
- Docker Desktop が起動していないと、`docker compose up` は `dockerDesktopLinuxEngine` のパイプが見つからないというエラーになる

### 次にやること
- 軌跡の記録(features.md 2-1)を作り、振り返り画面に一日の軌跡を出す
- 低い画面で提案一覧シートが崩れる問題を直す
- 設定画面をどこから開くか決める

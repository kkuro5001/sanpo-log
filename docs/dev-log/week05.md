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

## 2026-11-05(軌跡の計画)

### やったこと
- 軌跡の入手元と保存先を決めた。過去の分は Google マップのタイムラインから取り込み、端末(drift)を正として保存し、セルフホストした Supabase に同期する([ADR 0011](../adr/0011-self-host-supabase.md)、[ADR 0012](../adr/0012-store-tracks-on-device-and-sync-to-supabase.md))
- ADR 0009(素の PostgreSQL)を廃止にし、0011 で置き換えた
- features.md に 2-7(タイムラインの取り込み)と 3-8(軌跡の同期)を追加した
- ログインは Supabase Auth のメールアドレス + パスワードにした([ADR 0013](../adr/0013-email-password-login-with-supabase-auth.md))。求めるのは同期を使うときだけで、ログインしなくても端末だけで使える(features 4-1・4-5)

### わかったこと・ハマったこと
- Google マップのタイムラインには公式の API がない。2024 年からデータは端末に保存されるようになり、手に入るのは利用者が端末から書き出す JSON だけ
- 書き出しの形式は公式に説明されておらず、これまでにも変わってきた(`Records.json` → 月ごとの Semantic Location History → `semanticSegments`)。形式ごとの変換処理を挟み、Google の形式を DB に持ち込まないことにした
- ADR 0009 で Supabase を見送った理由のうち、「停止する」「費用がかかる」はクラウド版の事情で、セルフホストなら当てはまらない。「認証を使わない」は、軌跡をサーバーに置くことにしたので当てはまらなくなった

### 次にやること
- Android でタイムラインを書き出し、形式を調べて docs/experiments/ に記録する
- 端末側の表(tracks / track_points / visits)と取り込み処理、振り返り画面を作る

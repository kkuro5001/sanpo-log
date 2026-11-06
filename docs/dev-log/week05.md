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

## 2026-11-06

### やったこと
- タイムラインを書き出した JSON の置き場所を `data/private/` に決め、`.gitignore` で除外した。それまでの `.gitignore` は `__pycache__/` と `*.pyc` しか除外していなかった
- 書き出した JSON の形式を調べるスクリプトを作った(`data/inspect_timeline.py`)。形式の推定(`semanticSegments` / `timelineObjects` / `locations` / 配列)、記録の種類ごとの件数、期間、キーの構造(出現回数・型・文字列の形)を出す
- 手作りの小さなサンプル(`semanticSegments` 形式と、古い `timelineObjects` 形式)で動くことを確かめた。実際に書き出したファイルではまだ試していない

### わかったこと・ハマったこと
- 位置情報の履歴は、結果を docs に貼ることを前提に、値を出さない作りにした。最初は数字だけを 9 に置き換えていたが、それでは場所の ID(`placeId`)や地名が「形」の欄にそのまま出てしまう。英字は x、漢字・かなは * に置き換えるように直した。実際の値は `--values` を付けたときだけ出し、`WALKING` や `HOME` のような大文字の定数に限った
- Windows の端末(cp932)では、Python の日本語の出力が文字化けする。`sys.stdout.reconfigure(encoding="utf-8")` で直した

### 次にやること
- Android でタイムラインを書き出して `data/private/` に置き、`inspect_timeline.py` で調べた結果を docs/experiments/ に記録する

## 2026-11-06(タイムラインの形式の調査)

### やったこと
- 実際に書き出したタイムライン(39.9 MB、2026-08-07 〜 11-05)を `inspect_timeline.py` で調べ、`semanticSegments` 形式だとわかった
- 取り込みの設計に使う数字(点の間隔・区間の長さ・visit の重なりなど)を集計するスクリプトを作った(`data/timeline_stats.py`)
- 結果を実験レポートにまとめた([experiments/google-timeline-format.md](../experiments/google-timeline-format.md))。features.md 2-7 を 🟨 にした

### わかったこと・ハマったこと
- `timelinePath` の点の間隔は中央値 7 分(90% で 13 分)。一方で散歩(`WALKING`)は中央値 8 分・403m なので、1 回の散歩に点が 1〜2 個しかない。タイムラインからは道筋までは描けない。道筋はアプリでの GPS 記録(2-1)で残すことになる
- `timelinePath` は `activity` とは別に、ちょうど 2 時間ごとの枠で区切られている
- 細かい測位(`rawSignals`)は直近 30 日分しか入っていない
- 座標は `"34.70°, 135.49°"` の文字列で、場所の名前は入っていない(`placeId` だけ)
- `visit` は入れ子(`hierarchyLevel` 0 / 1)になっていて、時間が重なる組がある
- 書き出しには Wi-Fi 機器の MAC アドレスや推定した自宅・職場も入っている。取り込まずに捨てる

### 次にやること
- 端末側の表(tracks / track_points / visits)を決める。入れ子の `visit` と、2 時間の枠になっている `timelinePath` の扱いを決めてから data-model.md に書く
- semanticSegments を自分たちの形に変える処理を作る

## 2026-11-06(軌跡の入手元の見直し)

### やったこと
- タイムラインの調査結果を受けて、散歩の軌跡はアプリ内の GPS 記録で残すことにした。タイムラインの取り込みは後回しにした([ADR 0014](../adr/0014-record-walks-with-in-app-gps.md))
- features.md の 2-7 を Should から Could に下げ、2-1 の備考に方針を書いた。ADR 0012 からは 0014 へのリンクを張った
- バックグラウンドの測位は Web で確かめられないため、Android の実機で確かめることにした。CLAUDE.md に実行コマンドを足した

### わかったこと・ハマったこと
- `flutter doctor` によると、Android SDK(36.1.0)は入っている。ただ、`cmdline-tools` がなく、ライセンスにも同意していないため、Android のビルドの前に準備が要る
- 実機はまだつないでいない(`flutter devices` に出てこない)

### 次にやること
- Android のビルド環境を整え、実機で今のアプリ(地図・提案)が動くか確かめる
- GPS 記録(2-1)の測位の間隔・精度・記録の始め方を決めて作る

# week06

開発 6 週目の作業メモ。

## 2026-11-09

### やったこと
- 散歩の軌跡を端末に保存する処理を作った(features.md 2-1 を 🟨 に、[ADR 0015](../adr/0015-save-raw-gps-points-on-manual-start.md))
  - 端末内 DB に `tracks` / `track_points` を追加し、スキーマを v3 にした(`frontend/lib/core/database/app_database.dart`)。軌跡を消すと点も消えるように、外部キー制約を有効にした
  - モデル `frontend/lib/features/tracks/track.dart`、保存先 `track_repository.dart`、測位の取得元 `position_source.dart`、記録の開始・終了 `track_recorder.dart`
  - 地図画面の右下に「記録を始める」/「記録を終える(N 点)」ボタンを足した。現在地ボタンは小さくしてその上に置いた
  - Android はフォアグラウンドサービスの権限(`FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_LOCATION` / `POST_NOTIFICATIONS` / `WAKE_LOCK`)、iOS は `UIBackgroundModes` の `location` を足した
- 位置情報の権限の確認を `checkLocationPermission()`(`location_providers.dart`)に切り出し、現在地の取得と記録の両方から使うようにした
- テストを追加した: `test/track_repository_test.dart`(4 件)、`test/track_recorder_test.dart`(6 件)、偽の測位 `test/helpers/fake_position_source.dart`。全 34 件が通る

### わかったこと・ハマったこと
- geolocator はフォアグラウンドサービスの宣言(`foregroundServiceType="location"`)をプラグイン側のマニフェストに持っているが、`FOREGROUND_SERVICE` などの権限はアプリ側で宣言する必要がある
- 記録を画面を開いているときに始めるなら、Android 10 以降でもフォアグラウンドサービスで画面を消した後の測位が続けられ、「常に許可」(`ACCESS_BACKGROUND_LOCATION`)は要らない。審査や権限の説明が軽くなる
- iOS で `allowBackgroundLocationUpdates` を有効にしたまま `UIBackgroundModes` に `location` がないと、起動時に落ちる。今は iOS で確かめられないので、Info.plist に先に入れておいた
- geolocator の `Position` は、高度や速度が取れないときも 0 を返す。0 と区別するため、`altitudeAccuracy` / `speedAccuracy` が 0 のときは null として保存した
- 点の書き込みは非同期なので、届いた順に書くために Future をつないだ待ち行列にした。終えるときは待ち行列が空になってから終了日時を付ける

### 次にやること
- Android のビルド環境を整え(`cmdline-tools`、ライセンスの同意)、実機で画面を消したまま記録が続くかを確かめる。点の間隔と電池の減り方を `docs/experiments/` に記録する
- 保存した軌跡を振り返り画面の地図に線で描く(2-4)
- Android 13 以降の通知の権限をアプリから求めるか決める

## 2026-11-09(アプリ ID の変更)

### やったこと
- アプリ ID を雛形の `com.example.app` から `dev.sanpoplus.app` に変えた。OSM タイルの User-Agent(`home_map_screen.dart` の `userAgentPackageName`)ですでに使っていた名前に揃えた
  - Android: `android/app/build.gradle.kts` の `namespace` と `applicationId`。`MainActivity.kt` を `kotlin/dev/sanpoplus/app/` に移し、`package` を書き換えた
  - iOS / macOS: `project.pbxproj` の `PRODUCT_BUNDLE_IDENTIFIER`(テスト用の `RunnerTests` も)、macOS の `AppInfo.xcconfig`
  - Linux: `linux/CMakeLists.txt` の `APPLICATION_ID`

### わかったこと・ハマったこと
- アプリ ID を変えると、端末からは別のアプリとして扱われ、アプリ専用の保存領域(端末内 DB の `sanpo.sqlite` がある場所)も変わる。軌跡の記録は端末にしかないので、実機で記録を始める前に変えておいた
- Android ではビルドしていない(ビルド環境が未整備)。`namespace` と `MainActivity` のパッケージが合っていないとビルドで落ちるので、実機の準備ができたら最初に確かめる

### 次にやること
- Android のビルド環境を整え、新しい ID でビルドできるか確かめる

## 2026-11-09(frontend/ への移動と Docker での起動)

### やったこと
- DB・API・Web 版をリポジトリ直下の `compose.yaml` でまとめて起動できるようにした([ADR 0016](../adr/0016-run-dev-stack-with-docker-compose.md))
  - `backend/Dockerfile`(Go をビルドして alpine で動かす。`/healthz` のヘルスチェックつき)
  - `frontend/Dockerfile` と `frontend/nginx.conf`(`flutter build web` して nginx で配る。Flutter は PC と同じ 3.44.0)
  - `data/Dockerfile` と `seed` サービス(`import_spots.py` の SQL を psql で流す)
  - `.env.example`(ポートと DB の接続情報)。`.env` を `.gitignore` に足した
  - 旧 `backend/compose.yaml` を消した。既存のボリューム `backend_db-data` を名前で指定して使い続けている
- Flutter アプリのフォルダを `app/` から `frontend/` に移し、CLAUDE.md・README・spec・スクリプトのパスを書き換えた
- DB と API を新しい構成で起動し、`/healthz` が ok、既存のスポット 595 件が残っていること、`GET /cells/xn0q51/spots` が返ることを確かめた
- Web 版をビルドして起動し、`http://localhost:8787` で `index.html`・`main.dart.js`・`sqlite3.wasm`(`application/wasm`)・アセットが返ること、API が `http://localhost:8787` からの呼び出しを許可すること(CORS)を確かめた
- `docker compose --profile seed run --rm seed` で 595 件を投入できることを確かめた
- ファイルを移したあとに空で残った `app/` を消した

### わかったこと・ハマったこと
- `app/` は VS Code(Dart の言語サーバー、Java/Gradle の拡張機能)が開いていると、`git mv app frontend` が `Permission denied` で失敗する。フォルダごとの名前の変更はできないが、ファイルを 1 件ずつ `git mv` すれば VS Code を開いたままでも移せた。空になった `app/` は VS Code が手放したあとに消せた
- 1 件ずつ移すと、先に `app/.gitignore` が移った時点で `app/build/` などが除外対象でなくなる。未追跡のファイルとして一緒に移ったが、`frontend/` 側で再び除外されるので問題はなかった。移したあとは `flutter pub get` で `.dart_tool/` のパスを作り直す
- Compose はプロジェクト名をフォルダ名から決めるため、`backend/compose.yaml` を直下に移すとボリューム名が変わり、DB が空になる。`volumes.db-data.name` に旧名を書いて引き継いだ。代わりに「別のプロジェクトで作られたボリューム」という警告が毎回出る
- 旧構成の DB コンテナ(`backend-db-1`)が 5433 番を持ったまま残っていたので消した(ボリュームは消していない)
- この PC の `backend/.env` は `POSTGRES_PORT=5433`。直下の `.env` も同じ値にした
- Python のスクリプト(`data/`)はアプリやサーバーの実行時には使っていない。使うのはスポットの収集・アセット化・DB への投入と、タイムラインの調査のとき

### 次にやること
- Android のビルド環境を整え、新しい ID とフォルダでビルドできるか確かめる
- CI(`.github/workflows/`)で `flutter test` と `go test` を動かす

## 2026-11-09(空のフォルダの整理と README の追記)

### やったこと
- 中身が空で Git にも入っていなかった `api/` と `experiment/` を消した。どちらも 10 月 5 日のフォルダ構成の作成時に作ったもの
- README は構想の記述を残したまま、今の状態を書き足した
  - 「主な機能」に、現在の実装状況の表と、細かい状態は features.md にあることを追加
  - 「ディレクトリ構成」に `frontend/lib/` や `backend/internal/` の中身、`compose.yaml`・`.env.example` を足し、まだないもの(`api/`・`deploy/`・`experiments/`、ADR 0001・0002・0004 など)に「(未作成)」と付けた
  - 「検証結果」に、計測はまだで `experiments/` も未作成であることを書いた
  - 「開発ロードマップ」の 1・2 ヶ月目を 🟨 にし、どこまで進んだかを書いた

### わかったこと・ハマったこと
- Git は空のフォルダを記録しないため、`api/` と `experiment/` は README に書かれていても、clone した環境には存在しなかった。README の構成図と実際のフォルダがずれていた(`experiment/` と `experiments/` で名前も違っていた)

### 次にやること
- 機能を実機で確かめたら、README の「主な機能」のチェックと実装状況の表を更新する

## 2026-11-09(地図の現在地と位置情報の権限の確認)

### やったこと
- 地図の画面で、実際の現在地を表示するようにした(`frontend/lib/features/home/home_map_screen.dart`)
  - これまでは、現在地が調査エリア(梅田・豊中・千里中央)の外にあると、地図もマーカーもエリアの中心に寄せていたため、実機では自分の位置が地図に出なかった
  - 現在地マーカーは実際の現在地に出し、歩くと 5m ごとに動く(`livePositionProvider`、`frontend/lib/features/location/location_providers.dart`)。現在地が取れたら地図もそこへ動かす
  - スポットを探す中心(提案範囲の円)は、これまでどおり調査エリアの外ならエリアの中心に寄せる
- 位置情報の権限の確認で、原因(許可ダイアログで拒否・設定で拒否・位置情報サービスがオフ・測位の失敗)を返すようにし(`checkLocationAccess`)、地図の上の案内に「許可する」「設定を開く」「もう一度」のボタンを付けた。設定から戻ったら確かめ直す
- 「現在地へ」ボタンは、現在地がわかっていればそこへ地図を動かし、わからなければ権限の確認からやり直すようにした
- テストを追加した(`frontend/test/location_on_map_test.dart`、5 件)。全 39 件が通る

### わかったこと・ハマったこと
- Android では、OS の許可ダイアログを閉じたときにもアプリの onResume が呼ばれる。「戻ってきたら確かめ直す」を許可ダイアログで拒否された状態にも当てると、確かめ直すたびにダイアログが出て止まらなくなる。確かめ直すのは、設定で直すしかない状態(設定で拒否・位置情報サービスがオフ)のときだけにした
- 途中で、OS のダイアログの前にアプリ独自の確認ダイアログを挟む作りを考えたが、依頼の意図と違ったため取りやめた

### 次にやること
- Android 実機で、許可ダイアログ・現在地マーカー・記録を確かめる

## 2026-11-09(振り返りに記録の一覧を出す)

### やったこと
- 振り返りの画面に、記録した散歩の一覧を出すようにした(features.md 2-8 を追加して ✅)
  - `frontend/lib/features/history/history_screen.dart`: 新しい順に、日付・開始〜終了の時刻・歩いた時間・距離・点の数を出す。記録中のものは「記録中」と出す
  - `frontend/lib/features/history/history_providers.dart`: `trackSummariesProvider`。記録を始めたとき・終えたときに読み直す
  - `frontend/lib/features/tracks/track_repository.dart` に `fetchSummaries()`、`track.dart` に `TrackSummary` と `pathLengthMeters()` を追加
- テストを追加した(`test/history_screen_test.dart` 3 件、`test/track_repository_test.dart` に 1 件)。`test/app_shell_test.dart` は一覧のデータを差し替えるようにした。全 43 件が通る

### わかったこと・ハマったこと
- 一覧を記録の状態(`trackRecorderProvider`)ごと watch すると、点が増えるたびに全部の軌跡を読み直してしまう。`select` で「記録中の軌跡の ID」だけを見て、始めた・終えたときだけ読み直すようにした
- 下部タブは `IndexedStack` で両方の画面を最初から作るため、地図のタブしか見ていなくても振り返りの一覧は起動時に読まれる。外枠のテストで DB を使わないよう、一覧のデータも差し替える必要があった
- 距離はノイズ除去前の点をつないでいるので、立ち止まっている間の GPS のぶれも距離に入る。ノイズ除去(2-2)を作ったら、表示する距離もそちらに揃える

### 次にやること
- 一覧から選んだ散歩の軌跡を地図に線で描く(2-4)
- Android 実機で、記録 → 一覧に出るまでを確かめる

## 2026-11-09(振り返りで日付と時間を選んで軌跡を地図に描く)

### やったこと
- 振り返りの画面で、日付と時間の範囲を選び、その範囲の軌跡を地図に線で描くようにした([ADR 0017](../adr/0017-select-history-by-day-and-time-range.md)、features 2-4 を 🟨)
  - 日付は前の日・次の日・カレンダー、時間は 0:00〜24:00 のスライダー(15 分刻み)。始点・終点に「始」「終」の印
  - その日の散歩の一覧をタップすると、時間の範囲がその散歩の開始〜終了に合う
  - 範囲内の距離・時間・点の数を出す
- 時刻の範囲で点を取り出す `fetchPointsBetween` と、索引 `track_points(recorded_at)` を追加した(スキーマ v4)
- テストを追加・書き直した(`test/history_screen_test.dart` 6 件、`test/track_repository_test.dart` に 1 件)。全 47 件が通る

### わかったこと・ハマったこと
- 将来は一日単位で自動で記録する方針なので、軌跡の ID ではなく時刻で点を引く形にした。ID を単位にすると、一日 1 本の長い軌跡になったときに一部だけを見られない
- flutter_map の `initialCameraFit` は最初に作ったときしか効かない。選び直すたびに軌跡に合わせるため、地図の `key` に「日付・範囲・点の数」を入れて作り直している
- 時間のスライダーを動かすたびに DB を読むと重いので、ドラッグ中は表示だけを変え、指を離したとき(`onChangeEnd`)に読み直す
- v2 以前から上げるときは、v3 の移行で表を作った時点で新しい索引も一緒にできている。v4 の移行で索引を作るのは v3 から上げるときだけにした(二重に作るとエラーになる)

### 次にやること
- 実機で記録した点を見て、ノイズ除去(2-2)の閾値を決める
- 線の色を時刻でグラデーションにする(2-4 の残り)
- 一日中記録したときの点の多さへの対策(表示の間引き)

## 2026-11-09(アプリの表示名)

### やったこと
- アプリの表示名を雛形の `app` から `sanpo+` にした
  - Android: `frontend/android/app/src/main/AndroidManifest.xml` の `android:label`
  - iOS: `frontend/ios/Runner/Info.plist` の `CFBundleDisplayName`(ホーム画面に出る名前)。`CFBundleName` は記号を避けて `sanpo`
  - Web: `frontend/web/manifest.json` の `name` / `short_name`、`frontend/web/index.html` の `<title>` と `apple-mobile-web-app-title`

### わかったこと・ハマったこと
- 表示名はアプリ ID(`dev.sanpoplus.app`)とは別で、変えても端末の保存領域や記録には影響しない

### 次にやること
- Linux・Windows・macOS の表示名(ウィンドウのタイトルなど)は `app` のまま。デスクトップ版を作るときに揃える

## 2026-11-09(アプリを閉じても記録を続ける:段階 1)

### やったこと
- 「アプリが起動していないときも記録したい」という要望を、2 段階に分けた。段階 1 は「ボタンで始めた記録を、アプリを閉じても終えるまで続ける」、段階 2 は「一日中自動で記録」
- 段階 1 を作った([ADR 0018](../adr/0018-keep-recording-after-app-closed-on-android.md))
  - Android は flutter_foreground_task(11.0.3)のフォアグラウンドサービスの中の裏の処理で、測位と点の保存を行う(`frontend/lib/features/tracks/background_recording.dart`)
  - 点を保存する処理を `recording_session.dart` に、どこで記録するかの切り替えを `recording_service.dart` に分けた。iOS・Web はこれまでどおりアプリの中で記録する
  - アプリを開き直したら、裏で記録が続いていれば「記録中」の表示に戻す。通知に「記録を終える」ボタンを付けた
  - DB を WAL モードにし、`busy_timeout` を設定した。`finishTrack` は終えていない軌跡だけを閉じるようにした
  - マニフェストに記録用のサービス(`foregroundServiceType="location"`)を宣言し、`main()` で裏の処理との通信の口を開くようにした
- テストを追加した(`test/recording_session_test.dart` 4 件、`test/track_recorder_background_test.dart` 6 件、`test/track_repository_test.dart` に 2 件)。全 59 件が通る
- `flutter build web` と `flutter build apk --debug` が通ることを確かめた

### わかったこと・ハマったこと
- 今の作り(geolocator のフォアグラウンドサービス)でも、画面を消すだけなら記録は続く。止まるのは、アプリを閉じたとき・OS に終了させられたとき。点を保存する処理が画面の Flutter エンジンの中にあり、画面ごと消えるため
- flutter_foreground_task の iOS 版は、強制終了で止まり、15 分ごとに約 30 秒しか動かない。位置の記録には使えないので、iOS はアプリの中の記録のままにした
- drift の `shareAcrossIsolates` は、別の Flutter エンジン(裏の処理)の間では効かない。画面と裏の処理がそれぞれ DB に接続するので、WAL と `busy_timeout` で同時の書き込みに備えた
- 記録処理を作った時点で DB に接続すると、地図の画面のウィジェットテストで「タイマーが残っている」エラーになった。アプリの中で記録する場合は、保存先を関数で受け取り、記録を始めたときに初めて作るようにした
- パッケージを追加した直後の `flutter test` は、初回のコンパイルで 15 分かかった。2 回目は約 2 分

### 次にやること
- Android 実機で確かめる: 記録中にアプリを閉じても点が増え続けるか、通知の点の数と「記録を終える」ボタン、開き直したときの表示
- 段階 2(一日中自動で記録)の方針を ADR で決める(「常に許可」、再起動後の自動開始、電池を抑える工夫、Google Play の申告)

## 2026-11-10(CLAUDE.md の整理)

### やったこと
- ルートの `CLAUDE.md` を整理した
  - 「扱いに注意するファイル」を追加した(`data/private/` の位置情報を外に出さない、`.env` / `backend/.env` を編集・出力しない)
  - spec の更新ルールの詳細と、ADR・experiments・dev-log の書き方・テンプレートを `docs/CLAUDE.md` に移した。ルートには「必ず docs に残す」、どこに何を書くかの表、作業終了時のチェックを残した
  - 「更新した docs も伝える」を「作業報告」の項目にまとめた
  - 「ブランチ」の節を追加した(`main` から `feature/` などのブランチを切って作業し、プルリクエストでマージする。名前の付け方はこれまでのブランチに合わせた)
  - 「spec から参照されているのに存在しない ADR を作る」を消した。docs と README から参照している ADR(0003、0005〜0018)はすべてあるため

### わかったこと・ハマったこと
- サブディレクトリの `CLAUDE.md` は、そのディレクトリのファイルを読んだときに読み込まれる。docs を新しく書くだけだと読まれないことがあるので、ルートから `docs/CLAUDE.md` へのリンクと「書く前に読む」を残した

## 2026-11-10(アプリを閉じたあとの記録を実機で確認)

### やったこと
- Android 実機で、記録を始めてからアプリを閉じても、軌跡が保存されることを確かめた([ADR 0018](../adr/0018-keep-recording-after-app-closed-on-android.md) の段階 1)
- `docs/spec/features.md`(2-1)、`docs/spec/logic.md`(5-2)、README の実装状況の表を、確認済みの内容に更新した

### わかったこと・ハマったこと
- フォアグラウンドサービスの裏の処理で測位と保存をする作りで、画面の Flutter エンジンが消えても記録が続くことが実機で確かめられた

### 次にやること
- 通知の「記録を終える」ボタン、開き直したときに「記録中」の表示に戻ること、OS に止められたあとの作り直しを実機で確かめる(今回の確認には含まれていないので未確認として残す)
- 段階 2(一日中自動で記録)の方針を ADR で決める

## 2026-11-12(Android 実機で記録した軌跡のデータを確認)

### やったこと
- Android 実機で記録した散歩 1 回分の DB を `adb exec-out run-as` で取り出し(`data/private/android/`、コミットしない)、軌跡の型と数値の傾向を調べた([experiments/android-track-data.md](../experiments/android-track-data.md))
- 調べるためのスクリプト `data/inspect_tracks_db.py` を追加した。座標・高度・日時・ID・スポットの件数は出さず、型・件数・統計量だけを出す
- `docs/spec/data-model.md` に日時の保存形式(INTEGER の UNIX 秒)を、`docs/spec/logic.md`(5・6)に実機での結果を書き足した
- `CLAUDE.md` のよく使うコマンドに、DB の取り出し方とスクリプトの使い方を足した

### わかったこと・ハマったこと
- 型はすべて drift の定義どおりだった。日時は INTEGER の UNIX 秒で、ミリ秒ではない
- 測位の間隔は中央値 5 秒、点どうしの距離は最小 5.0m・中央値 6.2m で、`distanceFilter` と測位間隔の設定どおりだった。`accuracy` は最大 14.7m、高度・速度は全点で取れた
- WAL モードなので、記録のほとんどがまだ `sanpo.sqlite-wal` 側にあった(本体 53KB、WAL 3.9MB)。`-wal` も取り出さないと記録が読めない
- 高度は土地の高さから地域が絞れるので、座標と同じく docs に値を出さないことにした

### 次にやること
- GPS ノイズの除去の閾値を決めるため、精度が落ちる条件(ビルの谷間・地下・屋内)でも記録する
- 1 時間の散歩で電池の減り方を計測する(non-functional.md)

## 2026-11-12(GPS ノイズの除去)

### やったこと
- GPS ノイズの除去を作った(features.md 2-2 を ✅ に、[ADR 0019](../adr/0019-clean-gps-noise-when-reading.md))
  - `frontend/lib/features/tracks/track_cleaner.dart` の `cleanTrack`。精度(30m)・速さ(5m/s)で点を外し、途切れ(60 秒かつ 50m)で線を分け、Douglas-Peucker(3m)で間引く。閾値は `TrackCleaningOptions` にまとめた(暫定)
  - 保存した点は書き換えず、読むときに行う。振り返りの地図の線は `rangeLinesProvider` から描き、範囲のまとめと散歩の一覧の距離もノイズを除いた線の長さにした。点の数は保存した点のまま
- テストを追加した: `test/track_cleaner_test.dart`(9 件)、`test/history_screen_test.dart` に 1 件。地図のテストの点は、間引きで消えない折れ線に変えた。全 69 件が通る
- 実機の記録(203 点)にかけると、外れた点はなく、43 点に間引かれ、距離は 1,294m → 1,287m になった([experiments/android-track-data.md](../experiments/android-track-data.md) に追記)
- `docs/spec/logic.md`(6)、`docs/spec/features.md`(2-2・2-4)、README の実装状況とロードマップを更新した

### わかったこと・ハマったこと
- `distanceFilter`(5m)があるので、立ち止まっている間は点が出ない。「点の間が長い」だけで途切れとみなすと、信号待ちのたびに線が切れる。時間と距離の両方を条件にした
- 直前に残した点と比べて速さを見るだけだと、最初の点が飛んでいたときに後ろの点がすべて外れる。続けて 3 回外れたらそこから線を作り直すようにした
- 速さは端末の `speed` ではなく、点どうしの距離と時刻から出した。`speed` が null の端末があり、飛んだ点では `speed` も当てにならない

### 次にやること
- 精度が落ちる条件(ビルの谷間・地下・屋内)で記録し、外れた点が落ちるか、ふつうの点を落としすぎないかを見て閾値を見直す
- README の「軌跡データの処理」に、フィルタ前後の比較画像を入れる(場所が分からない形にする)

## 2026-11-12(振り返りの線を時刻で色分け)

### やったこと
- 振り返りの地図の線を、測位した時刻で色を変えて描くようにした(features.md 2-4 を ✅ に、[ADR 0020](../adr/0020-color-history-lines-by-time.md))
  - `frontend/lib/features/history/time_gradient.dart`: 選んだ範囲の最初の時刻を青、最後を橙にし、紫を通して 24 段階で塗り分ける。点と点の間ごとに色を決め、同じ色が続く間を 1 本にまとめる
  - `history_screen.dart`: 白い縁取りの線を下に敷き、その上に色の線を重ねる。地図の左下に、最初と最後の時刻と色の凡例を出す
- テストを追加・変更した: `test/time_gradient_test.dart`(4 件)、`test/history_screen_test.dart`(地図の線の層と色、凡例)。全 73 件が通る
- `docs/spec/screens.md` を更新した。前回のノイズ除去で更新し忘れていた地図・範囲のまとめの説明(「ノイズ除去なし」のまま)も直した。`features.md`(2-4)、README のチェックリストと実装状況も更新した

### わかったこと・ハマったこと
- flutter_map 8.3 の `Polyline.gradientColors` は、線の最初と最後の点を結ぶ直線の向きに色を変えるだけで、道に沿っては変わらない。行って戻る散歩では両端が同じような色になるので使わなかった
- 色の違う線に `borderStrokeWidth` で縁を付けると、つなぎ目で次の線の白い縁が前の線の上に描かれ、白い切れ目が出る。縁取りは別の層に 1 本で敷いた

### 次にやること
- 実機で見た目を確かめる(色の見やすさ、凡例の位置)。今回はテストでしか確かめていない
- 滞在の自動検出(features.md 2-3)

## 2026-11-12(滞在の自動検出)

### やったこと
- 軌跡から滞在を見つける処理を作った(features.md 2-3 を ✅ に、[ADR 0021](../adr/0021-detect-stays-from-gaps-and-radius.md))
  - `frontend/lib/features/tracks/stay_detector.dart` の `detectStays`。ノイズを除いた点(間引く前)から、半径 40m に 5 分以上とどまった区間を滞在にする。閾値は `StayDetectionOptions` にまとめた(暫定)
  - ノイズ除去から、間引く前までを `removeNoise` として切り出した(`track_cleaner.dart`)。間引くと滞在中の点が消えるため
  - 振り返りの地図に、滞在した場所を古い順の番号で出す。範囲のまとめに「滞在 N か所」を足した(`rangeStaysProvider`)
- テストを追加・変更した: `test/stay_detector_test.dart`(7 件)、`test/history_screen_test.dart`(滞在の番号とまとめ)。全 80 件が通る
- 実機の記録では滞在は 0 件だった(ずっと歩いていたので妥当)。`docs/experiments/android-track-data.md` に追記した
- `docs/spec/logic.md`(7)、`features.md`(2-3・2-5)、`screens.md`、README のチェックリストと実装状況を更新した

### わかったこと・ハマったこと
- `distanceFilter` で立ち止まっている間は点が出ず、屋内では精度が落ちて点が外れる。範囲内の点の最初〜最後で長さを測ると、立ち寄りでいちばん長い時間が抜ける。次に点が出た時刻から、そこまで歩く時間を引いて「出た時刻」を見積もることにした
- 起点から半径内の点をまとめるやり方だと、歩いて近づく途中の点が起点になり、1 か所の滞在が前後 2 つに分かれた(テストで 3 か所と出た)。前後の歩いている点を削り、続いた滞在をまとめ直す手順を足した
- 「・ 滞在 1 か所」を足すと、範囲のまとめがスマホの幅(テストの画面)に収まらず、はみ出しのエラーになった。折り返すようにした

### 次にやること
- 店に入る・ベンチで休むなどを含む散歩を記録し、滞在の見落とし・余計な滞在がないかを見て閾値を見直す
- 2-5: 滞在の時刻の一覧と、近くのスポットとの対応
- 実機で見た目を確かめる(番号の印、まとめの折り返し)

## 2026-11-12(履歴の削除)

### やったこと
- 振り返り画面から散歩を削除できるようにした(features.md 4-3 を ✅ に、[ADR 0022](../adr/0022-delete-finished-walks-from-history.md))
  - `TrackRepository.deleteTrack`: 終了日時のある軌跡だけを消す。点は外部キー(`ON DELETE CASCADE`)で一緒に消える
  - `trackDeletionProvider`(`history_providers.dart`): 記録中の散歩は消さず、消したら一覧・地図・まとめを読み直す
  - 一覧の散歩の右にメニュー(︙)を足し、「この散歩を削除」→ 確認のダイアログ → 削除。記録中の散歩にはメニューを出さない
- テストを追加した: `test/track_repository_test.dart` に 1 件、`test/history_delete_test.dart`(2 件、インメモリの DB で削除して読み直すまで)。全 83 件が通る
- `docs/spec/screens.md`・`data-model.md`・`features.md`、README のチェックリストと実装状況を更新した

### わかったこと・ハマったこと
- 記録中の軌跡を消すと、裏の処理の点の書き込みが外部キー制約で失敗する。画面でメニューを出さないだけでなく、DB を消す条件に「終了日時がある」を入れて、画面と裏の処理が同時に動いても消えないようにした
- `PopupMenuItem.onTap` からダイアログを開くと、メニューを閉じる処理でダイアログまで閉じないか心配だったが、Flutter のこのバージョンは先にメニューを閉じてから `onTap` を呼んでいた
- インメモリの DB を使う画面のテストでは、`runAsync` で実際の非同期処理を動かすと、地図のタイルのキャッシュが `path_provider` を呼んで `MissingPluginException` になった。テストで一時フォルダを返すようにした(provider を差し替えるほかの画面のテストでは表に出ていなかった)

### 次にやること
- 同期を作るときに、消した軌跡をサーバーにも伝える仕組みを足す
- 日付ごと・すべてをまとめて消す操作(設定画面と一緒に)
- 4-2 プライバシーゾーン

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

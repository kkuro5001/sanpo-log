# CLAUDE.md

sanpo+(散歩中に寄り道先を提案し、歩いた軌跡を残すアプリ)のリポジトリ。全体像は [README.MD](README.MD)、仕様は [docs/spec/](docs/spec/) を参照する。

## 構成

| ディレクトリ | 内容 | 状態 |
|---|---|---|
| `frontend/` | Flutter アプリ(Riverpod / google_maps_flutter・flutter_map / geolocator / drift)。地図は Android・iOS が Google マップ、Web が OpenStreetMap([ADR 0038](docs/adr/0038-show-maps-with-google-maps-on-mobile.md))。Google マップの API キーは Git に入らない `frontend/android/local.properties` の `MAPS_API_KEY` に書く。`Dockerfile` で Web 版をビルドして nginx で配る | 地図表示・周辺スポット表示、端末内 DB での周辺検索、散歩の軌跡の保存まで実装済み |
| `backend/` | Go API サーバー + PostgreSQL / PostGIS(Docker) | `GET /cells/{geohash}/spots` を実装済み。アプリから呼んでいる。まだ取得していないマス目は Overpass(`OVERPASS_URL`)からその場で取って保存する([ADR 0027](docs/adr/0027-fetch-spot-cells-on-demand-from-self-hosted-overpass.md))。`OVERPASS_URL` がなければ取りに行かない([ADR 0028](docs/adr/0028-do-not-query-overpass-unless-configured.md)) |
| `data/` | スポット収集・DB 投入・タイムライン調査のスクリプト(Python、標準ライブラリのみ。`pbf_probe.py` だけ pyosmium が要る)。アプリやサーバーの実行時には使わない | 調査用。`import_spots.py` は Docker の seed からも使う |
| `compose.yaml` | DB・API・Web 版をまとめて起動する Docker Compose([ADR 0016](docs/adr/0016-run-dev-stack-with-docker-compose.md))。設定は直下の `.env`(`.env.example` を写す) | |
| `docs/` | 仕様書・設計判断・実験・開発ログ | 下記のルールで更新する |
| `deploy/` | 自宅サーバーで動かす Docker Compose | `compose.yaml`: API・Web 版。CD が LXC 106 で使い、DB は LXC 107 の Supabase に読むだけのロールでつなぐ([ADR 0031](docs/adr/0031-deploy-to-home-server-from-cd.md))。設定はサーバーの `~/sanpo/deploy.env`(`deploy/.env.example` を写す)。`overpass/`: 関西の Overpass の設定。**起動しておらず、使わない方針**(スポットは PBF から取り込む。[ADR 0030](docs/adr/0030-import-spots-from-kansai-pbf.md)) |
| `.github/workflows/` | CI/CD(GitHub Actions。自宅サーバーのセルフホストランナーで動かす。[ADR 0025](docs/adr/0025-ci-cd-with-github-actions.md)) | `ci.yml`: プルリクエストと main で analyze・test・Go のテスト(PostGIS つき)・イメージのビルド(`frontend/` と `ci.yml` が変わっていなければ Flutter の分は飛ばす。[ADR 0029](docs/adr/0029-skip-flutter-ci-when-unchanged.md))。`cd.yml`: main で CI が通ったら API・Web 版のイメージを GHCR に push し、同じランナーで自宅サーバーのコンテナを入れ替える |

アプリのコードは `frontend/lib/features/<機能名>/` に機能単位で置き、機能をまたぐもの(DB、geohash など)は `frontend/lib/core/` に置く。スポットは端末内 DB(drift)から読む。DB への取り込み元は API(`--dart-define=SANPO_API_BASE_URL` 指定時)か、指定がなければ `frontend/assets/spots/*.json`(調査用アセット。梅田・豊中・千里中央だけ)。スポットを探す中心は起動時の現在地。

## よく使うコマンド

```bash
# まとめて起動(Docker)。Web 版 http://localhost:8787 / API http://localhost:8081
docker compose up -d --build                     # コードを変えたあとも同じコマンドでビルドし直す
docker compose --profile seed run --rm seed      # スポットを DB に投入(初回・アセットを更新したとき)
docker compose ps                                # 状態の確認
docker compose logs -f api                       # ログ
docker compose down                              # 停止(DB の中身は残る)

# アプリ(PC の Flutter で直接動かす。ホットリロードしたいとき・テスト・Android 実機)
cd frontend && flutter pub get
cd frontend && flutter analyze
cd frontend && flutter test
cd frontend && dart run build_runner build   # drift のテーブル定義を変えたとき
cd frontend && flutter run -d chrome          # この PC は Windows 版をビルドできないため Web で確認する
cd frontend && flutter run -d chrome --web-port=8788 --dart-define=SANPO_API_BASE_URL=http://localhost:8081   # API から取得(8787 は Docker の Web 版が使う)
cd frontend && flutter run -d <Android 端末の ID>   # バックグラウンドでの測位は Web で確かめられないため Android 実機で確認する(flutter devices で ID を調べる)

# サーバー(PC の Go で直接動かすとき。DB は docker compose up -d db で起動)
cd backend && go run ./cmd/server        # backend/.env を読む。Docker の api と同時に動かすなら ADDR を 8081 以外にする
cd backend && go test ./...              # DB を使うテストは TEST_DATABASE_URL を設定したときだけ動く

# スポットデータの取得とアセット化
cd data && python overpass_probe.py --lat <緯度> --lon <経度> --radius 1000 --name <エリア名>
cd data && python to_asset.py output/<エリア名>_r1000.json ../frontend/assets/spots/<エリア名>.json

# 関西の PBF からの抜き出し(調査用。仮想環境に osmium と psutil が要る。PBF はリポジトリに入れない)
cd data && python -I -X utf8 pbf_probe.py <PBF> <出力する JSON> --compare ../frontend/assets/spots/toyonaka.json

# 上の結果を、関西の全体として DB に入れる(境界の .poly は Geofabrik から取得。消えたスポットは DB からも消える)
python data/import_spots.py --region <kansai.poly> <抜き出した JSON> | docker compose exec -T db psql -U sanpo -d sanpo -v ON_ERROR_STOP=1

# Google マップのタイムライン(書き出した JSON は data/private/ に置く。.gitignore で除外済み)
cd data && python inspect_timeline.py private/Timeline.json   # 形式(キーの構造)を調べる。値は出さない
cd data && python -I timeline_stats.py private/Timeline.json  # 点の間隔・区間の長さなどの数値の傾向

# Android 実機の端末内 DB(デバッグビルドのみ。-wal / -shm も同じように取り出す)
adb exec-out run-as dev.sanpoplus.app cat app_flutter/sanpo.sqlite > data/private/android/sanpo.sqlite
cd data && python -I inspect_tracks_db.py private/android/sanpo.sqlite   # 軌跡の型と数値の傾向。座標・高度・日時は出さない
```

## 言語

**ユーザーへの返信は必ず日本語で書く。**

## コーディング方針

- 新しくファイルを作るときは、**ファイルの一番上にそのファイルの仕様を書く**(何のためのファイルか、何をするか、使い方・前提)。書き方は各言語のドキュメントコメントに従う(Dart は `///` または `//`、Go は `// Package ...`、Python は docstring、Markdown は見出し直後の説明文)。例は `data/to_asset.py` の冒頭
- コメント・ドキュメント・コミットメッセージは日本語で書く
- 周囲のコードの書き方(命名・コメント量・構成)に合わせる
- 変更後は `flutter analyze` と `flutter test` を通す

## ブランチ

- 作業を始める前に `main` から作業用のブランチを切る。`main` に直接コミットしない
- ブランチ名は `<種類>/<kebab-case の内容>`。種類は `feature/`(機能の追加・変更)、`fix/`(不具合の修正)、`docs/`(docs だけの変更)、`chore/`(設定・依存関係などそれ以外)。例 `feature/background-recording`
- 1 つのブランチには 1 つの作業だけを入れる。別の作業を始めるときは新しいブランチを切る
- `main` へは GitHub のプルリクエストでマージする。コミット・push・プルリクエストの作成はユーザーに頼まれたときだけ行う

## 扱いに注意するファイル

- `data/private/` の中身(位置情報)を読み上げたり、ログ・docs・コミットに含めたりしない。調べるときは `inspect_timeline.py` / `timeline_stats.py` のように値を出さないスクリプトを使う
- `.env` / `backend/.env` を編集しない・内容を出力しない。設定項目を変えるときは `.env.example` を更新し、手元の `.env` への反映はユーザーに頼む

---

## docs への記録ルール

**作業の結果は会話の中だけで終わらせず、必ず `docs/` に書き残す。** 何を作るか・なぜそうしたか・どう確かめたかを後から追えるようにするのが目的。各ファイルの書き方・テンプレートは [docs/CLAUDE.md](docs/CLAUDE.md) にあるので、docs を書く前に読む。

### どこに何を書くか

| ディレクトリ | 書く内容 | 書くタイミング |
|---|---|---|
| `docs/spec/` | 仕様(何を作るか) | 機能の追加・変更、データ構造の変更、仕様の確定時 |
| `docs/adr/` | 設計判断の記録(なぜそうしたか) | 技術・方式・データ定義などを選んだとき、方針を変えたとき |
| `docs/experiments/` | 実験レポート(どう確かめたか) | 計測・調査・比較実験を行ったとき |
| `docs/user-test/` | ユーザーテストの記録 | ユーザーテストの実施後 |
| `docs/dev-log/` | 週ごとの開発メモ | 作業の区切りごと(毎回追記) |

### 作業終了時のチェック

コードを変更したら、作業を終える前に次を確認する。

1. `docs/spec/` の該当ファイルが実装と一致しているか(状態・最終更新日)
2. 設計判断をしたなら `docs/adr/` に記録したか
3. `docs/dev-log/` に今回の作業を追記したか
4. README のチェックリスト・ロードマップに反映すべき変更がないか

---

## 作業報告

依頼を終えるたびに、**行ったことを毎回報告する。** 小さな作業でも省略しない。

- 作成・変更・削除したファイル(パスつき)と、それぞれ何をしたか(更新した docs のファイルも含める)
- 実行したコマンドとその結果(テスト・解析が失敗した場合はそのまま伝える)
- コミット・push をしたか、していないか
- 推測で決めたこと、やらなかったこと、確認してほしい点

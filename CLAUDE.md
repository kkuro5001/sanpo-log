# CLAUDE.md

sanpo+(散歩中に寄り道先を提案し、歩いた軌跡を残すアプリ)のリポジトリ。全体像は [README.MD](README.MD)、仕様は [docs/spec/](docs/spec/) を参照する。

## 構成

| ディレクトリ | 内容 | 状態 |
|---|---|---|
| `frontend/` | Flutter アプリ(Riverpod / flutter_map / geolocator / drift)。`Dockerfile` で Web 版をビルドして nginx で配る | 地図表示・周辺スポット表示、端末内 DB での周辺検索、散歩の軌跡の保存まで実装済み |
| `backend/` | Go API サーバー + PostgreSQL / PostGIS(Docker) | `GET /cells/{geohash}/spots` を実装済み。アプリから呼んでいる |
| `data/` | スポット収集・DB 投入・タイムライン調査のスクリプト(Python、標準ライブラリのみ)。アプリやサーバーの実行時には使わない | 調査用。`import_spots.py` は Docker の seed からも使う |
| `compose.yaml` | DB・API・Web 版をまとめて起動する Docker Compose([ADR 0016](docs/adr/0016-run-dev-stack-with-docker-compose.md))。設定は直下の `.env`(`.env.example` を写す) | |
| `docs/` | 仕様書・設計判断・実験・開発ログ | 下記のルールで更新する |
| `.github/workflows/` | CI/CD | 雛形のみ(中身は空) |

アプリのコードは `frontend/lib/features/<機能名>/` に機能単位で置き、機能をまたぐもの(DB、geohash など)は `frontend/lib/core/` に置く。スポットは端末内 DB(drift)から読む。DB への取り込み元は API(`--dart-define=SANPO_API_BASE_URL` 指定時)か、指定がなければ `frontend/assets/spots/*.json`(調査用アセット)。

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

# Google マップのタイムライン(書き出した JSON は data/private/ に置く。.gitignore で除外済み)
cd data && python inspect_timeline.py private/Timeline.json   # 形式(キーの構造)を調べる。値は出さない
cd data && python -I timeline_stats.py private/Timeline.json  # 点の間隔・区間の長さなどの数値の傾向
```

## 言語

**ユーザーへの返信は必ず日本語で書く。**

## コーディング方針

- 新しくファイルを作るときは、**ファイルの一番上にそのファイルの仕様を書く**(何のためのファイルか、何をするか、使い方・前提)。書き方は各言語のドキュメントコメントに従う(Dart は `///` または `//`、Go は `// Package ...`、Python は docstring、Markdown は見出し直後の説明文)。例は `data/to_asset.py` の冒頭
- コメント・ドキュメント・コミットメッセージは日本語で書く
- 周囲のコードの書き方(命名・コメント量・構成)に合わせる
- 変更後は `flutter analyze` と `flutter test` を通す

---

## docs への記録ルール

**作業の結果は会話の中だけで終わらせず、必ず `docs/` に書き残す。** 何を作るか・なぜそうしたか・どう確かめたかを後から追えるようにするのが目的。

### どこに何を書くか

| ディレクトリ | 書く内容 | 書くタイミング |
|---|---|---|
| `docs/spec/` | 仕様(何を作るか) | 機能の追加・変更、データ構造の変更、仕様の確定時 |
| `docs/adr/` | 設計判断の記録(なぜそうしたか) | 技術・方式・データ定義などを選んだとき、方針を変えたとき |
| `docs/experiments/` | 実験レポート(どう確かめたか) | 計測・調査・比較実験を行ったとき |
| `docs/user-test/` | ユーザーテストの記録 | ユーザーテストの実施後 |
| `docs/dev-log/` | 週ごとの開発メモ | 作業の区切りごと(毎回追記) |

### docs/spec/ の更新

既存のファイルを更新する。新しいファイルは原則作らない。

| ファイル | 更新する場面 |
|---|---|
| `features.md` | 機能の着手・完了時に「状態」列を ⬜ / 🟨 / ✅ で更新。機能を追加したら行を足す |
| `screens.md` | 画面の追加・レイアウト変更・遷移の変更 |
| `data-model.md` | モデル・DB スキーマ・カテゴリ定義の変更 |
| `logic.md` | 提案・ノイズ除去・滞在判定などのアルゴリズムの実装・変更 |
| `non-functional.md` | 目標値の変更、計測結果が出たときの「現状」列 |

- 冒頭の `最終更新: YYYY-MM-DD` を更新日に書き換える
- 実装済み / 未実装を明記する(「確定」「検討メモ」を混ぜない)
- 実装ファイルがあればパスを書く(例 `frontend/lib/features/spots/spot.dart`)

### docs/adr/ の書き方

ファイル名は `NNNN-kebab-case-title.md`(連番は既存の最大値 + 1)。一度書いた ADR は書き換えず、方針を変えるときは新しい ADR を作って旧 ADR の状態を「廃止(NNNN で置き換え)」にする。

```markdown
# NNNN. タイトル

- 状態: 提案 / 採用 / 廃止(NNNN で置き換え)
- 日付: YYYY-MM-DD

## 背景
何が問題だったか。前提となる制約や調査結果。

## 決定
何を選んだか。

## 検討した選択肢
| 選択肢 | 良い点 | 悪い点 |
|---|---|---|

## 結果
この決定によって何が良くなり、何が課題として残るか。
```

spec から参照されているのに存在しない ADR(例: `0007-spot-category-definition.md`)があれば、内容がわかる範囲で作成する。

### docs/experiments/ の書き方

`<実験名>.md`。目的・条件(端末、回線、ツール、パラメータ)・手順・結果(数値・表)・考察を書く。再現に使ったスクリプトやコマンドも載せる。結果が出たら `docs/spec/non-functional.md` と README の「検証結果」も更新する。

### docs/dev-log/ の書き方

`weekNN.md`(開発開始週を week01 とする)に、作業の区切りごとに日付見出しで追記する。

```markdown
## YYYY-MM-DD

### やったこと
- 

### わかったこと・ハマったこと
- (README の「苦労した点と学んだこと」の材料になるので具体的に書く)

### 次にやること
- 
```

### 作業終了時のチェック

コードを変更したら、作業を終える前に次を確認する。

1. `docs/spec/` の該当ファイルが実装と一致しているか(状態・最終更新日)
2. 設計判断をしたなら `docs/adr/` に記録したか
3. `docs/dev-log/` に今回の作業を追記したか
4. README のチェックリスト・ロードマップに反映すべき変更がないか

ユーザーに報告するときは、更新した docs のファイルも一緒に伝える。

---

## 作業報告

依頼を終えるたびに、**行ったことを毎回報告する。** 小さな作業でも省略しない。

- 作成・変更・削除したファイル(パスつき)と、それぞれ何をしたか
- 実行したコマンドとその結果(テスト・解析が失敗した場合はそのまま伝える)
- コミット・push をしたか、していないか
- 推測で決めたこと、やらなかったこと、確認してほしい点

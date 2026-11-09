# 0016. ローカル開発の DB・API・Web 版を Docker Compose でまとめて起動し、Flutter は frontend/ に置く

- 状態: 採用
- 日付: 2026-11-09

## 背景

これまでのローカル開発では、DB だけを Docker(`backend/compose.yaml`)で起動していた。API は `go run`、Web 版は `flutter run -d chrome` で PC から直接動かしていた。この方法では、次のことが繰り返し起きていた(dev-log week05・week06)。

- `flutter run` を止めても、子プロセスの dart が 8787 番を使ったまま残る。次の起動の前に、手で探して止める必要がある
- DB・API・Web 版を、別々のターミナルで、決まった順番に起動する必要がある
- API のポート(この PC は 8080 が他で使われているため 8081)や CORS の許可オリジンを、`.env` と起動コマンドの両方で揃える必要がある
- 動くかどうかが、PC に入っている Flutter・Go のバージョンに左右される

あわせて、リポジトリの構成を `frontend/`(Flutter)と `backend/`(Go)に揃え、役割が名前でわかるようにしたい。

## 決定

**リポジトリ直下の `compose.yaml` で、DB(`db`)・API サーバー(`api`)・Web 版(`web`)をまとめて起動する。Flutter アプリは `app/` から `frontend/` に移す。**

- `db`: これまでと同じ `postgis/postgis:17-3.5`。既存のボリューム(`backend_db-data`)を名前で指定して使い続け、投入済みのスポットを引き継ぐ
- `api`: `backend/Dockerfile` で Go をビルドし、alpine で動かす。`/healthz` で DB との接続を確かめるヘルスチェックを付け、DB が起動してから起動する
- `web`: `frontend/Dockerfile` で `flutter build web` し、nginx で配る。Flutter のイメージは PC と同じ 3.44.0 に固定する。API の URL はビルド時に渡す。API が起動してから起動する
- `seed`: スポットを DB に投入する(`data/import_spots.py` + psql)。`up` では起動せず、`docker compose --profile seed run --rm seed` で使う
- どのポートも `127.0.0.1` だけで待ち受ける。ポートと DB の接続情報はリポジトリ直下の `.env` で変える(`.env.example` を写す)。書かなければ `compose.yaml` の既定値を使う
- 各サービスに `restart: unless-stopped` を付け、Docker Desktop を起動し直したら自動で戻るようにする
- 旧 `backend/compose.yaml` は消す

PC の Flutter・Go で直接動かす方法も残す。ホットリロード、テスト、Android 実機での確認は、引き続き PC から行う。

Dart のパッケージ名(`pubspec.yaml` の `name: app`)は変えない。変えるとテストの `import 'package:app/...'` をすべて書き換えることになるが、フォルダ名と揃える以上の利点がないため。

## 検討した選択肢

### Web 版の動かし方

| 選択肢 | 良い点 | 悪い点 |
|---|---|---|
| **ビルドして nginx で配る(採用)** | 起動が速く、毎回同じように動く。プロセスが残る問題が起きない。本番の配り方に近い | ホットリロードができない。コードを変えるたびにビルドし直す(数分かかる) |
| コンテナの中で `flutter run -d web-server` を動かす | ホットリロードができる | Windows とコンテナの間でファイルの変更通知が届きにくく、リロードが不安定。開発用サーバーなので、PC で動かすときと同じ問題が残る |
| Web 版は Docker に入れない | 作るものがない | 「プロセスが残る」「起動の順番」の問題が残る |

### API の実行イメージ

| 選択肢 | 良い点 | 悪い点 |
|---|---|---|
| **alpine(採用)** | `wget` があり、ヘルスチェックが書ける | distroless より少し大きい |
| distroless | 小さく、攻撃面が少ない | シェルも `wget` もなく、ヘルスチェックのためにサーバーにサブコマンドを足す必要がある |

### 既存の DB のボリューム

| 選択肢 | 良い点 | 悪い点 |
|---|---|---|
| **既存のボリューム名(`backend_db-data`)を指定する(採用)** | 投入済みのスポットがそのまま使える。新しく clone した環境でも、同じ名前で作られるので動く | 起動のたびに「別のプロジェクトで作られたボリューム」という警告が出る |
| `external: true` で既存のボリュームを使う | 警告が出ない | ボリュームがない環境(新しく clone したとき)では起動できない |
| 新しいボリュームを作る | 名前がすっきりする | スポットを投入し直す必要がある |

## 結果

### 良くなること

- `docker compose up -d --build` の 1 回で、DB・API・Web 版がそろって起動する。起動の順番は Compose が守る
- ポートを使ったまま残るプロセスの問題が、Docker で動かす分にはなくなる
- PC の Flutter・Go のバージョンが変わっても、Docker の中のバージョンは変わらない
- スポットの投入が、PC の Python がなくても行える

### 課題として残ること

- Web 版はコードを変えるたびにビルドし直す必要がある。細かい画面の調整は、PC の `flutter run` を使う
- Flutter のイメージ(`ghcr.io/cirruslabs/flutter`)は数 GB あり、初回のビルドは時間がかかる
- PC の Flutter を上げたら、`frontend/Dockerfile` のバージョンも揃える
- `backend/.env`(`go run` 用)とリポジトリ直下の `.env`(Docker 用)に、DB の接続情報が二重にある
- 自宅サーバーでの運用構成(`deploy/`)はまだない。開発用の `compose.yaml` とは別に作る
- 過去の ADR(0007・0008・0010)と dev-log(week04・week05)にある `app/` のパスは、当時の記録としてそのまま残している

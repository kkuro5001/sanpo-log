# 0025. GitHub Actions を自宅サーバーのセルフホストランナーで回し、main で通ったコミットのイメージを GHCR に push する

- 状態: 採用(自宅サーバーへの配置は [0031](0031-deploy-to-home-server-from-cd.md) で追加)
- 日付: 2026-11-30

## 背景

[ADR 0016](0016-run-dev-stack-with-docker-compose.md) で DB・API・Web 版をコンテナにまとめた。一方で `.github/workflows/` は空のファイルだけで、次のことを手元で確かめるしかなかった。

- `flutter analyze` / `flutter test` が通るか(CLAUDE.md で変更のたびに求めている)
- `go vet` / `go test` が通るか。DB を使うテスト(`TEST_DATABASE_URL`)は PostGIS を手で起動したときしか動かない
- 3 つのイメージ(`backend/`・`frontend/`・`data/` の Dockerfile)がビルドできるか
- drift の生成コード(`app_database.g.dart`)をテーブル定義の変更のあとに作り直し忘れていないか

あわせて、次の事情がある。

- リポジトリは非公開で、GitHub のホストランナーには使える時間の上限がある。Flutter の SDK と数 GB の Flutter イメージを毎回ダウンロードしてビルドすると、時間を多く使う
- サーバーは自宅で運用する(README)。将来の配置(`deploy/`)も同じマシンで行う
- 自宅サーバーで動かすときに、サーバー上で毎回ゼロからビルドしたくない

## 決定

**CI・CD のすべてのジョブを、自宅サーバー(Linux、Docker あり)に置いたセルフホストランナー(`runs-on: [self-hosted, linux]`)で動かす。`ci.yml` でプルリクエストと main への push のたびに検査し、`cd.yml` で main の CI が成功したコミットの API・Web 版のイメージを GitHub Container Registry(GHCR)に push する。自宅サーバーへの配置はまだ自動化しない。**

### CI(`.github/workflows/ci.yml`)

| ジョブ | 内容 |
|---|---|
| frontend | Flutter 3.44.0(Dockerfile・PC と同じ)で `build_runner build` → 生成コードに差分がないか、`flutter analyze`、`flutter test` |
| backend | PostGIS(`postgis/postgis:17-3.5`)をサービスとして起動し、`backend/db/init/*.sql` を DB のコンテナの psql で流してから `gofmt -l`、`go vet`、`go test`(`TEST_DATABASE_URL` を設定するので DB のテストも動く) |
| docker | api / web / seed の 3 つのイメージをビルドする(push しない) |

- 同じブランチに続けて push したら古い実行を止める(`concurrency`)
- CI 用の DB のパスワード(`sanpo-ci`)はジョブの中だけで使う使い捨ての値なので、Secrets にしない

### CD(`.github/workflows/cd.yml`)

- `workflow_run` で CI の完了を受け、**main への push で動いた CI が成功したときだけ** 動く。手で動かす `workflow_dispatch` も残す
- `ghcr.io/<owner>/sanpo-api`・`sanpo-web` に、コミットの SHA と `latest` のタグを付けて push する。手で main 以外のブランチを選んだときは SHA のタグだけにする
- 認証は `GITHUB_TOKEN`(`packages: write`)。追加の Secrets は要らない。ジョブが終わると `docker logout` されるので、サーバーに認証情報は残らない
- Web 版に焼き込む API の URL は、リポジトリの Variables `SANPO_API_BASE_URL` から渡す。未設定なら空になり、同梱アセットのスポットを使う(今の Web 版の既定と同じ)
- seed のイメージは開発機で使うだけなので push しない
- `concurrency: cd`(取り消さない)で順番に動かし、古いコミットが `latest` を後から上書きしないようにする

### セルフホストで動かすための書き方

| 気をつけること | 書き方 |
|---|---|
| マシンに状態が残る | Flutter・Go は `subosito/flutter-action`・`actions/setup-go` でランナーのツールキャッシュに入れ、2 回目からはダウンロードしない。GitHub のキャッシュ(`actions/cache`)には上げない(`cache: false`) |
| Flutter を使うジョブを決まったランナーに寄せたい | ランナーに `flutter` のラベルを付け(`./config.sh --labels flutter`)、Flutter を使うジョブ(CI の `frontend`、CI・CD の web のイメージ)は `[self-hosted, linux, flutter]`、それ以外は `[self-hosted, linux]` で動かす。ランナーを増やしても、Flutter の SDK やイメージの層を持つマシンで動く |
| 本番の DB とポートがぶつかる | CI の PostGIS はホストのポートを指定せず(`ports: [5432]`)、空いているポートに出す。接続先は `job.services.db.ports['5432']` から作る |
| サーバーに psql を入れたくない | スキーマは `docker exec` で DB のコンテナの中の psql から流す |
| root で作られたファイルが作業フォルダに残る | ジョブコンテナ(`container:`)は使わない。中で root として動くと、次のジョブの checkout が消せないファイルが残るため |
| イメージのビルドが遅い | `setup-buildx-action` を使わず、サーバーの Docker(docker ドライバ)でビルドする。層のキャッシュがサーバーに残り、CI でビルドした層を CD でも使う。CI のイメージには決まった名前(`sanpo-ci-<image>:latest`)を付け、名前のないイメージが毎回増えないようにする |

## 検討した選択肢

### どこで動かすか

| 選択肢 | 良い点 | 悪い点 |
|---|---|---|
| **自宅サーバーのセルフホストランナー(採用)** | ホストランナーの時間の上限を使わない。Flutter の SDK やイメージの層が残るので、2 回目から速い。将来の配置(`deploy/`)も同じマシンで行える | サーバーが止まっていると CI が動かない。ランナーの更新・ディスクの掃除を自分で行う。リポジトリのコードがサーバーの上で動く |
| GitHub のホストランナー | 毎回きれいな環境で動く。管理が要らない | 非公開リポジトリでは時間の上限がある。Flutter のイメージのビルドを毎回ほぼゼロから行う |
| 開発用の Windows PC(WSL2) | 手元にある | PC を閉じると CI が止まる。開発中の作業と CPU・ポートを取り合う |

### CD で何をするか

| 選択肢 | 良い点 | 悪い点 |
|---|---|---|
| **GHCR への push まで(採用)** | `deploy/` がまだなくても作れる。どのコミットのイメージかを SHA のタグでたどれる。追加の Secrets が要らない | 自宅サーバーへの反映は手で行う |
| 自宅サーバーへの配置まで(同じランナーで `docker compose up -d`) | push したら反映まで終わる。ランナーが同じマシンなので SSH も Tailscale も要らない | `deploy/` の構成が先に要る。CI のジョブと本番のコンテナが同じ Docker に同居することの扱いを決める必要がある |
| Docker Hub に push | よく使われている | 別のアカウントとトークンが要る。GitHub のリポジトリと権限がまとまらない |

### CD をいつ動かすか

| 選択肢 | 良い点 | 悪い点 |
|---|---|---|
| **`workflow_run` で CI の成功を待つ(採用)** | テストが落ちたコミットのイメージを作らない | ワークフローが 2 つに分かれ、CD は main にある `cd.yml` で動く(ブランチ上で `cd.yml` を変えても、マージするまで試せない) |
| CI と同じワークフローに `needs:` で push のジョブを足す | 1 つのファイルで完結する | プルリクエストのときは飛ばす条件を各所に書くことになる。CI と CD の権限(`packages: write`)が混ざる |
| main への push で CI と並べて動かす | 早く終わる | テストが落ちても `latest` が更新される |

### 生成コードの扱い

| 選択肢 | 良い点 | 悪い点 |
|---|---|---|
| **CI で作り直して差分を見る(採用)** | 生成し忘れを止められる。コミット済みの生成コードを使う今の運用を変えない | build_runner の分だけ CI が数分遅くなる |
| CI で作り直すだけ(差分は見ない) | 必ず通る | リポジトリの生成コードが古いままでも気づけない |

## 結果

### 良くなること

- プルリクエストを開けば、analyze・test・DB を使う Go のテスト・3 つのイメージのビルドが自動で確かめられる
- main に入ったコミットのイメージが GHCR にそろい、どのコミットのイメージかを SHA のタグでたどれる
- ホストランナーの時間を使わず、Flutter の SDK やイメージの層を使い回せる

### 課題として残ること

- **リポジトリを公開にするときは、セルフホストランナーをそのまま使わない。** 公開リポジトリでは、他人のフォークからのプルリクエストのコードが自宅サーバーで動くおそれがある。公開するなら、フォークからの実行に承認を必須にするか、プルリクエストの CI だけホストランナーに戻す
- ランナーが 1 台なので、ジョブは 1 つずつ動く。CI の 5 つのジョブ(matrix を含む)は順番に動く
- サーバーの Docker にイメージ・層・ビルドのキャッシュがたまる。ときどき `docker image prune` / `docker builder prune` で掃除する(自動化はしていない)
- 自宅サーバーへの配置はまだ手で行う。`deploy/` を作るときに、同じランナーで反映するかを別の ADR で決める
- GHCR のパッケージは最初の push では非公開で作られる。サーバーから pull するには `docker login ghcr.io` が要る
- web のイメージは API の URL をビルド時に焼き込むため、URL を変えたら CD を動かし直す必要がある
- Android 版のビルド(APK)は CI に入れていない。署名鍵の扱いを決めるときに足す
- x64 のサーバーを前提にしている。arm64 のサーバーでは Flutter の SDK の入れ方を確かめ直す

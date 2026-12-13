# sanpo+

**寄り道が見つかる。歩いた街が残る。電波がなくても途切れない。**

散歩中に「少し先にある、寄り道する価値のある場所」を教えてくれて、歩いた道のりと出会った場所が自分だけの地図として残っていくスマホアプリです。
路地裏や地下など電波が不安定な場所でも体験が途切れないよう、オフラインファーストと HTTP/3 を軸にした通信設計を行っています。サーバーは自宅サーバーで運用し、公開経路は Cloudflare Tunnel、管理用の経路は Tailscale に分けています。

---

## 目次

- [背景と課題](#背景と課題)
- [主な機能](#主な機能)
- [アーキテクチャ](#アーキテクチャ)
- [技術スタック](#技術スタック)
- [設計のポイント](#設計のポイント)
- [検証結果](#検証結果)
- [ディレクトリ構成](#ディレクトリ構成)
- [セットアップ](#セットアップ)
- [開発ロードマップ](#開発ロードマップ)
- [苦労した点と学んだこと](#苦労した点と学んだこと)
- [今後の課題](#今後の課題)
- [データの出典とライセンス](#データの出典とライセンス)

---

## 背景と課題

知らない街を目的なく歩くのが好きなのですが、すぐ近くに面白い場所があっても、存在を知らずに素通りしていることに気づきました。

既存の地図アプリは目的地が決まっている人には便利ですが、「何を探すか」を自分で決めて検索する必要があり、目的のない散歩には向いていません。また、多くのアプリは通信できることを前提に作られており、散歩で歩くような路地裏や地下では読み込みが止まってしまいます。さらに、どこを歩いてどこに寄ったかは記憶にしか残らず、次の散歩でもつい同じ道を通ってしまいます。

sanpo+ は、こうした課題を次の 3 つのアプローチで解決します。

1. **発見する**:歩いているだけで、進行方向の少し先にある見どころを提案する
2. **振り返る**:歩いた軌跡と立ち寄った場所を、一日の流れとして見返せる
3. **途切れない**:電波が弱い場所や回線の切り替え時でも、体験が止まらない

---

## 主な機能

チェックは、実機で動作を確かめて完成としたものに付けます。機能ごとの細かい状態(未着手・着手中・完了)は [docs/spec/features.md](docs/spec/features.md) にあります。

**現在の実装状況(2026-11-30)**

| 機能 | 状況 |
|---|---|
| 周辺スポットの地図表示・詳細・半径調整・カテゴリ絞り込み | 実装済み(現在地の周りを表示。調査エリアの選択はなくした) |
| サーバーからのスポット取得 | 実装済み(`GET /cells/{geohash}/spots`。スマホ内の DB に保存して表示)。関西全体を PBF から取り込める([ADR 0030](docs/adr/0030-import-spots-from-kansai-pbf.md)。PC の DB と API で確かめた。アプリでの表示と自宅サーバーは未確認) |
| 散歩の軌跡の記録 | 着手中。ボタンで記録を始め・終え、測位した点をスマホ内に保存する。Android はアプリを閉じても記録が続く(実機で確認済み)。振り返り画面で日付・時間を選んで軌跡を地図に表示できる。地図の線と距離は GPS のノイズを除き、電車などに乗った区間を歩きと分けてから出し、線は時刻で色を変えて歩いた順に伸びていくように再生し、滞在した場所に番号を出す。終えた散歩は振り返り画面から削除できる。一日中の自動記録はこれから |
| 進行方向の優先・近づいたら通知・HTTP/3・プライバシーゾーン | 未着手 |

### スポット提案
- [ ] 現在地と進行方向から、徒歩圏内のスポットを提案
- [ ] スポットに近づいたら通知(スマホはポケットに入れたままで OK)
- [ ] 「定番寄り〜穴場寄り」の度合いを調整
- [ ] 「静か」「景色」「歴史」などの気分タグで絞り込み

### 軌跡の記録と振り返り
- [ ] バックグラウンドでの軌跡記録
- [x] GPS ノイズの除去と滞在の自動検出(電車・新幹線などに乗った区間は歩きと分けて表示)
- [x] 朝からの移動を、時間でグラデーションになった線で表示(歩いた順に描いていく再生つき)
- [ ] 立ち寄った場所を番号と時刻つきで表示
- [ ] 歩いたエリアを塗りつぶす「制覇率」(予定)

### 通信
- [ ] オフラインファースト(画面は常にスマホ内のデータを表示)
- [ ] 進行方向の先読み
- [ ] HTTP/3(QUIC)による通信

### プライバシー
- [ ] 自宅周辺を記録・表示から除外するプライバシーゾーン
- [x] 履歴の削除
- [ ] ログイン不要の匿名利用

---

## アーキテクチャ

```mermaid
flowchart LR
  subgraph APP["Flutter アプリ"]
    UI["画面"] --> LDB[("ローカルDB<br/>drift / SQLite")]
    LDB <--> SYNC["同期キュー<br/>先読み"]
  end

  SYNC <-->|"HTTP/3 (QUIC)"| CF["Cloudflare<br/>エッジ"]

  subgraph HOME["自宅サーバー (Docker)"]
    CFD["cloudflared"] --> API["Go API"]
    API --> PG[("PostgreSQL + PostGIS")]
  end

  CF <-->|"Cloudflare Tunnel<br/>(HTTP/2 or 1.1)"| CFD
  API --> REDIS[("Redis<br/>Upstash")]
  BATCH["スポット収集バッチ"] --> PG
  ADMIN["管理者の端末"] -.->|"Tailscale<br/>(SSH・監視)"| HOME
```

画面はスマホ内のローカル DB だけを読み、サーバーとの通信はその裏側で行います。そのため、通信が遅くても切れても画面は止まりません。

公開経路は Cloudflare Tunnel のみで、自宅ルーターのポートは開けていません。管理用のアクセスは Tailscale 内に閉じています。

---

## 技術スタック

| 領域 | 技術 |
|---|---|
| アプリ | Flutter / Riverpod / drift / geolocator / google_maps_flutter(Android・iOS)/ flutter_map(Web) |
| 通信 | cronet_http(Android)/ cupertino_http(iOS)による HTTP/3(Cloudflare エッジで終端) |
| API | Go / net/http / pgx / sqlc |
| API 仕様 | OpenAPI(oapi-codegen で Go、OpenAPI Generator で Dart を生成) |
| DB | PostgreSQL + PostGIS(自宅サーバーの Docker) |
| キャッシュ | Upstash Redis |
| インフラ | Docker / 自宅サーバー / Cloudflare Tunnel / Tailscale / GitHub Actions |
| データ収集 | Python / Overpass API / DuckDB |
| 検証 | tc netem / qlog / Wireshark |

---

## 設計のポイント

詳しい設計判断とその理由は [docs/adr](docs/adr) にまとめています。

### 1. オフラインファースト
スマホ内に送信待ちテーブル(アウトボックス)を持ち、記録したデータはまずローカルに保存してから、通信できるタイミングでサーバーに送ります。

- **冪等な送信**:送信データごとに一意な ID を付け、再送しても重複しないようにしています
- **再送制御**:失敗時は指数バックオフ+ジッターで間隔を延ばして再送します
- **差分同期**:スポット情報は前回取得以降の更新分だけを取得します

### 2. 進行方向の先読み
地図を geohash のマス目に区切り、直近の軌跡から計算した進行方向の先にあるマス目のスポットを、電波が良いうちに取得しておきます。回線の種類や応答時間に応じて、先読みする範囲を調整します。

### 3. HTTP/3(QUIC)
散歩中に Wi-Fi とモバイル回線が切り替わっても接続を維持しやすく、パケットロスのある環境にも強い HTTP/3 を採用しています。アプリ内で HTTP/1.1 と HTTP/3 を切り替えられるようにし、比較実験を行いました。

HTTP/3 は Cloudflare のエッジで終端し、Cloudflare から自宅サーバーまでは Tunnel 経由で HTTP/2 または HTTP/1.1 で通信します。この構成にした理由は次のとおりです。

- 自宅回線のポート開放や DDNS が不要になり、公開面を Tunnel だけに絞れる
- Go 側は通常の HTTP サーバーのままで、運用が単純になる
- Cloudflare の設定で HTTP/3 の ON/OFF を切り替えられ、同じ経路・同じサーバーで比較実験ができる

HTTP/3 が効くのは「スマホ〜Cloudflare 間」です。この区間が、散歩中に回線が不安定になる部分にあたります。

### 4. 軌跡データの処理
GPS の生データにはビル反射などによるノイズが多く含まれるため、次の処理を行っています。

- 誤差の大きい点と、徒歩ではありえない速度の点を除外(速い点がそろって続く区間は、消さずに電車などの「乗り物の区間」として分ける)
- Douglas-Peucker アルゴリズムによる点の間引き
- 一定範囲に一定時間とどまった区間を「滞在」として検出
- 記録が途切れた区間は線を分割し、不自然な直線を防止

<!-- フィルタ前後の比較画像を入れる -->

### 5. スポットデータの収集とスコアリング
OpenStreetMap、Foursquare Open Source Places、Wikipedia、自治体のオープンデータを統合し、重複を除いたうえで独自のカテゴリに分類しています。Wikipedia の閲覧数などから「知名度スコア」を算出し、定番と穴場のバランスを調整しています。

### 6. 自宅サーバーの運用とセキュリティ
サーバーは自宅で運用し、公開と管理の経路を分けています。

- **公開**:Cloudflare Tunnel 経由のみ。ルーターのポートは開けない
- **管理**:SSH や監視画面は Tailscale 内に閉じる
- **公開範囲**:外部に公開するのは API だけ

<!-- 自宅 LAN からの分離など、実施した対策を記入する -->

---

## 検証結果

<!-- 計測後に数値とグラフを記入する -->

### 関西の PBF からのスポットの抜き出し
PC で 118 秒・メモリ最大 266MB で、62,561 件を抜き出せました。以前に Overpass で取った 3 か所の 595 件のうち 592 件が一致しています([実験](docs/experiments/kansai-pbf-extraction.md))。PC の DB への投入も確かめました。

### 回線劣化環境での比較
Raspberry Pi をアクセスポイントにし、tc netem で遅延・パケットロスを再現した環境で計測しました。手順とスクリプトは [experiments/](experiments/) にあります。

> 計測はまだ行っていません(`experiments/` も未作成)。以下は計測の計画と、結果を書き込む表です。

計測の前提は次のとおりです。

- 計測対象の区間は、スマホ〜Cloudflare エッジ間(tc netem で劣化させる区間)
- API レスポンスは `Cache-Control: no-store` とし、Cloudflare のキャッシュの影響を排除
- HTTP/3 の ON/OFF は Cloudflare の設定で切り替え(同一の経路・同一のサーバー)
- 初回接続は TCP になりうるため、計測前に 1 回通信して Alt-Svc を学習させる

| 条件 | 対策なし | オフラインファースト | + 先読み | + HTTP/3 |
|---|---|---|---|---|
| 同期成功率(ロス 5%) | - | - | - | - |
| API 応答時間 p95(遅延 300ms) | - | - | - | - |
| 回線切り替え後の復帰時間 | - | - | - | - |

### 非機能要件の目標と結果

| 項目 | 目標 | 結果 |
|---|---|---|
| 周辺検索 API の応答時間 | 300ms 以内 | - |
| 1 時間の散歩での電池消費 | 10% 以内 | - |
| パケットロス 5% での同期成功率 | 100% | - |

### ユーザーテスト

| 指標 | 結果 |
|---|---|
| テスト参加者数 | - 人 |
| 寄り道率(提案のうち実際に立ち寄った割合) | - % |
| 翌週の継続率 | - % |

---

## ディレクトリ構成

「(未作成)」は、構想としては決まっているが、まだリポジトリにないものです。

```
sanpo-plus/
├── frontend/          # Flutter アプリ
│   ├── lib/
│   │   ├── core/      # 機能をまたぐもの(database: スマホ内 DB の定義、geo: geohash)
│   │   └── features/  # 機能ごとのコード(home: 地図と提案、spots: スポット、tracks: 軌跡の記録、
│   │                  #   history: 振り返り、location: 現在地、shell: 下部タブ)
│   ├── assets/spots/  # 調査用のスポットデータ(梅田・豊中・千里中央)
│   ├── test/
│   ├── Dockerfile     # Web 版をビルドして nginx で配る
│   └── nginx.conf
├── backend/           # Go API サーバー
│   ├── cmd/server/    # 起動処理
│   ├── internal/
│   │   ├── config/    # 環境変数の読み込み
│   │   ├── handler/   # HTTP の受け口(スポット取得、CORS、ログ)
│   │   ├── repository/# DB の読み書き
│   │   ├── service/   # (未作成)
│   │   └── cache/     # (未作成)Redis キャッシュ
│   ├── db/init/       # DB の初期スキーマ(初回起動時に実行)
│   ├── Dockerfile
│   └── .env.example   # PC の Go で直接動かすときの設定
├── data/              # スポット収集・アセット化・DB 投入・タイムライン調査のスクリプト
│                      #   (Python。アプリやサーバーの実行時には使わない。Dockerfile は投入用)
├── compose.yaml       # ローカル開発用(DB・API・Web 版をまとめて起動、スポットの投入)
├── .env.example       # compose.yaml の設定(ポート・DB の接続情報)
├── api/               # (未作成)OpenAPI 仕様書
├── deploy/            # 自宅サーバー用の Docker Compose(compose.yaml: API・Web 版。CD が使う。overpass/: 関西の Overpass。使わない方針)
├── experiments/       # (未作成)回線劣化実験の設定と計測スクリプト
├── .github/workflows/ # CI/CD(ci.yml: 解析・テスト・イメージのビルド、cd.yml: GHCR への push と自宅サーバーへの配置)
└── docs/              # 仕様書・設計判断の記録(ADR)・実験・開発ログ
```

```
docs/
├── spec/                  # 仕様書(何を作るか)
│   ├── features.md        # 機能一覧と優先度
│   ├── screens.md         # 画面設計・画面遷移
│   ├── data-model.md      # DB設計(サーバーとスマホ側)
│   ├── logic.md           # 提案・ノイズ除去・滞在判定などの考え方
│   └── non-functional.md  # 応答時間・電池消費などの目標値
├── adr/                   # 設計判断の記録(なぜそうしたか)
│   ├── 0001-use-flutter.md                        # (未作成)
│   ├── 0002-use-go-for-backend.md                 # (未作成)
│   ├── 0003-offline-first.md
│   ├── 0004-self-hosting-with-cloudflare-tunnel.md  # (未作成)
│   ├── 0005-terminate-http3-at-cloudflare.md
│   ├── ...                                        # 0006〜0016(スポットの取得元・カテゴリ、端末内検索、
│   │                                              #   サーバーの DB、下部タブ、軌跡の保存と同期、ログイン、
│   │                                              #   GPS 記録、Docker での起動 など)
├── experiments/           # 実験レポート(どう確かめたか)
│   ├── google-timeline-format.md   # Google マップのタイムラインの形式の調査
│   └── network-degradation.md      # (未作成)回線劣化環境での比較
├── user-test/             # ユーザーテストの記録
│   └── round1.md          # (未作成)
├── dev-log/               # 週ごとの開発メモ
│   └── week04.md〜        # week04 から記録している
└── privacy-policy.md      # (未作成)プライバシーポリシー
```

---

## セットアップ

### 必要なもの
- Flutter
- Go
- Docker

自宅サーバーで公開運用する場合は、次も必要です。

- Cloudflare アカウントと独自ドメイン(cloudflared でトンネルを作成)
- Tailscale(管理用)

ローカルでの開発には、cloudflared と Tailscale は不要です。

### 1. まとめて起動する(Docker)
DB・API サーバー・Web 版を Docker Compose でまとめて起動します。PC に Flutter や Go がなくても動きます。

```bash
cp .env.example .env                         # 初回だけ。ポートが既に使われていれば変える
docker compose up -d --build                 # DB・API・Web 版を起動(コードを変えたあとも同じ)
docker compose --profile seed run --rm seed  # スポットを DB に投入(初回・アセット更新時。何度流してもよい)
```

- Web 版: http://localhost:8787(`.env` の `WEB_PORT`)
- API: http://localhost:8081(`.env` の `API_PORT`)。`GET /healthz` で DB との接続を確かめられる
- 停止は `docker compose down`。DB の中身はボリュームに残る

Web 版はビルドしたものを nginx で配るため、ホットリロードはできません。コードを変えたら `docker compose up -d --build web` でビルドし直します。

ローカル開発では Tunnel を使わず、HTTP/1.1 で接続します。

### 2. PC で直接動かす(ホットリロード・テスト・実機)
```bash
docker compose up -d db                      # DB だけ Docker で起動

cp backend/.env.example backend/.env         # 初回だけ。POSTGRES_* はリポジトリ直下の .env と揃える
cd backend && go run ./cmd/server            # API(.env の ADDR。Docker の api と同時に動かすならポートを変える)

cd frontend
flutter pub get
# API から取得する場合。指定しなければ同梱アセットのスポットを使う
flutter run --dart-define=SANPO_API_BASE_URL=http://localhost:8081
```

Web 版(`flutter run -d chrome --web-port=8788`)で PC の API を呼ぶときは、`backend/.env` の `CORS_ALLOWED_ORIGINS` にそのオリジン(`http://localhost:8788`)を書く。

※ バックグラウンドでの位置取得や通知の動作確認、HTTP/3 の動作確認には実機が必要です。

### 3. スポットの取り込み
関西の PBF から必要なスポットを抜き出して DB に入れます([ADR 0030](docs/adr/0030-import-spots-from-kansai-pbf.md)・[0032](docs/adr/0032-mark-region-cells-and-delete-missing-spots.md))。先に、下の表(`spot_cells`)を足しておきます。

```bash
# 仮想環境に pip install osmium psutil をしておく。PBF などはリポジトリの外に置く
curl -L -C - -o kansai.osm.pbf https://download.geofabrik.de/asia/japan/kansai/kansai-latest.osm.pbf
curl -L -o kansai.poly https://download.geofabrik.de/asia/japan/kansai.poly
python -I -X utf8 data/pbf_probe.py kansai.osm.pbf kansai_spots.json
python data/import_spots.py --region kansai.poly kansai_spots.json | docker compose exec -T db psql -U sanpo -d sanpo -v ON_ERROR_STOP=1
```

API には、まだ取得していないマス目を Overpass からその場で取る機能もありますが、`.env` に `OVERPASS_URL` を書かなければ動きません([ADR 0028](docs/adr/0028-do-not-query-overpass-unless-configured.md))。自宅の Overpass(`deploy/overpass/`)は起動しておらず、使わない方針です。

既にある DB には、取得済みのマス目の表を手で足します(何度流してもよい)。
```bash
docker compose exec -T db psql -U sanpo -d sanpo -v ON_ERROR_STOP=1 < backend/db/init/002_spot_cells.sql
```

### 4. 自宅サーバーでの公開運用
main にマージすると、CD(`cd.yml` の `deploy` ジョブ)がセルフホストランナー(Proxmox の LXC 106)の上で `deploy/compose.yaml` を使い、サーバーの API と Web 版を新しいイメージに入れ替えます([ADR 0031](docs/adr/0031-deploy-to-home-server-from-cd.md))。

DB は持たず、LXC 107 のセルフホストの Supabase に、読むだけのロール `sanpo_api` でつなぎます([ADR 0034](docs/adr/0034-run-supabase-in-dedicated-lxc-with-minimal-services.md)・[0035](docs/adr/0035-api-connects-to-supabase-with-read-only-role.md))。スキーマとスポットは CD では流さず、Supabase に `postgres` で手で入れます。

外に出すのは Web 版のポート(既定 7878)だけです。Web 版の nginx が `/cells/` を API に転送するので、Web 版と API は同じ URL で配ります。

サーバーで一度だけ行う準備:

1. **Proxmox 本体で**、106 のランナーのユーザーに `~/sanpo/deploy.env` を作る。パスワードは 107 の `/root/sanpo-api-db.pass` から読み、画面には出さない。すでにファイルがあれば上書きせずに止まる
   ```bash
   PW=$(pct exec 107 -- cat /root/sanpo-api-db.pass)
   TENANT=$(pct exec 107 -- sh -c "grep '^POOLER_TENANT_ID=' /opt/supabase/.env | cut -d= -f2-")
   printf 'DATABASE_URL=postgres://sanpo_api.%s:%s@192.168.11.34:5432/postgres
WEB_BIND=127.0.0.1
WEB_PORT=7878
' "$TENANT" "$PW"      | pct exec 106 -- su - gh-runner -c 'umask 077; mkdir -p ~/sanpo; set -C; cat > ~/sanpo/deploy.env'
   unset PW TENANT
   pct exec 106 -- su - gh-runner -c 'ls -l ~/sanpo/deploy.env; cut -d= -f1 ~/sanpo/deploy.env'
   ```
   cloudflared が別の LXC・VM で動いているなら、`WEB_BIND` を 106 の LAN の IP にする
2. Cloudflare Zero Trust の Tunnel の公開ホスト名の転送先を `http://localhost:7878`(別のマシンなら `http://<WEB_BIND>:7878`)にする
3. GitHub のリポジトリの Settings → Secrets and variables → Actions → Variables の `SANPO_API_BASE_URL` に公開する URL(例 `https://sanpo.example.com`。末尾にパスを付けない)を設定する。未設定でもサイトは表示され、スポットはアプリに同梱したアセットを使う
4. Actions の画面で CD を「Run workflow」(main)で動かすか、main にマージする

サーバー(106)で状態を見るとき(ランナーの作業フォルダの `deploy/` で):

```bash
docker compose --env-file ~/sanpo/deploy.env ps
docker compose --env-file ~/sanpo/deploy.env logs -f api
```

- 前のコミットに戻すときは、Actions の CD を前の SHA で動かし直すか、`IMAGE_TAG=<SHA> docker compose --env-file ~/sanpo/deploy.env up -d` を実行する
- スキーマを変えたときは、Supabase に変更の SQL を手で流す

<!-- Cloudflare 側の設定(HTTP/3 の有効化、キャッシュ無効化)の手順を記入する -->

### 5. CI/CD(セルフホストランナー)
GitHub Actions は自宅サーバーのセルフホストランナーで動かします([ADR 0025](docs/adr/0025-ci-cd-with-github-actions.md))。

- `ci.yml`: プルリクエストと main への push で、`flutter analyze` / `flutter test`・Go のテスト(PostGIS つき)・3 つのイメージのビルド。`frontend/` と `ci.yml` が変わっていなければ、Flutter のテストと web のイメージのビルドは飛ばす([ADR 0029](docs/adr/0029-skip-flutter-ci-when-unchanged.md))
- `cd.yml`: main で CI が通ったら、`ghcr.io/<owner>/sanpo-api`・`sanpo-web` に SHA と `latest` のタグで push し、サーバーのコンテナを入れ替える(「4. 自宅サーバーでの公開運用」)

ランナーの用意(サーバーで一度だけ):

root でログインしていて `sudo` がない場合(Debian の最小構成など)は、`sudo` を外して実行する。

1. サーバーに Docker と `git` `curl` `jq` `unzip` `xz-utils` `zip` `tar` `libglu1-mesa` を入れる(`jq` は Flutter を入れる `subosito/flutter-action` が使う)。ディスクは 30 GB 以上、メモリは 4 GB 以上にする(Flutter の SDK とビルド用のイメージで数 GB ずつ使い、Web 版のコンパイルは 2〜3 GB のメモリを使う)
2. ランナーを動かすユーザーを作り、`docker` グループに入れる(`sudo useradd -m -s /bin/bash gh-runner`、`sudo usermod -aG docker gh-runner`)
3. GitHub のリポジトリの Settings → Actions → Runners → New self-hosted runner で Linux / x64 を選び、表示されるコマンド(ダウンロードと `./config.sh`)を **gh-runner ユーザーで** 実行する(`sudo -iu gh-runner` または `su - gh-runner` で切り替える。root で実行すると `Must not run with sudo` で止まる)。`./config.sh` には `--labels flutter` を付け、Flutter を使うジョブ(`frontend` と web のイメージ)を受け取れるようにする
   ```bash
   ./config.sh --url https://github.com/<owner>/sanpo-log --token <画面に出たトークン> --labels flutter
   ```
   途中の質問(グループ・名前・作業フォルダ)は Enter で既定のままでよい。グループの質問に名前を入れると、そのグループがないため止まる
4. サービスとして登録し、サーバーを起動し直しても動くようにする
   ```bash
   cd /home/gh-runner/actions-runner
   sudo ./svc.sh install gh-runner
   sudo ./svc.sh start
   ```
5. Settings → Runners でランナーが Idle になっていることを確かめる

- Web 版に焼き込む API の URL は、Settings → Secrets and variables → Actions → Variables の `SANPO_API_BASE_URL` で決める(公開する URL。未設定なら同梱アセットのスポットを使う)
- リポジトリは公開なので、他人のプルリクエストのコードがサーバーで動かないようにする([ADR 0033](docs/adr/0033-block-fork-jobs-on-self-hosted-runner.md))
  - GitHub の設定で、外部の人の PR は毎回承認を必須にしてある。**フォークの PR の実行は承認しない**
  - サーバーに `.github/runner/job-started.sh` を置き、フォークからのジョブを断る(設置の手順はファイルの冒頭)
- イメージやビルドのキャッシュがたまったら、`docker image prune` / `docker builder prune` で掃除する

---

## 開発ロードマップ

| 期間 | 内容 | 状態 |
|---|---|---|
| 1 ヶ月目 | 環境構築、スポット収集、周辺検索 API、提案表示(MVP) | 🟨 環境構築(Docker でまとめて起動)・スポット収集(調査用 3 エリア。関西全体は PBF から取り込む。PC の DB で確認済み)・マス目単位の取得 API・提案表示まで。進行方向の優先は未着手 |
| 2 ヶ月目 | 軌跡記録、ノイズ除去、振り返り画面、オフラインファースト化 | 🟨 軌跡の保存・振り返り画面・ノイズ除去まで。スポットはスマホ内の DB から表示している |
| 3 ヶ月目 | 先読み、Redis キャッシュ、HTTP/3、計測実験、仕上げ | ⬜ |

状態は ⬜ 未着手 / 🟨 着手中 / ✅ 完了。週ごとの作業は [docs/dev-log/](docs/dev-log/) にあります。

---

## 苦労した点と学んだこと

<!-- 開発中のメモをもとに記入する。例:
- GPS のノイズで軌跡が乱れた問題と、その解決方法
- 電波が切れたときに送信が重複した問題と、冪等性による解決
- Android で HTTP/3 を使うために Cronet を導入した経緯
- Cloud Run ではなく自宅サーバー + Cloudflare Tunnel を選んだ経緯と、HTTP/3 の終端位置の判断
-->

---

## 今後の課題

<!-- 例:
- ユーザー数が限られているため、スコアリングの妥当性は限られた条件でしか検証できていない
- iOS と Android で位置取得の挙動に差がある
- 対象エリアの拡大とデータ更新の自動化
- HTTP/3 が効くのはスマホ〜Cloudflare 間のみで、Cloudflare〜自宅間は HTTP/2 または HTTP/1.1
-->

---

## データの出典とライセンス

本アプリは以下のデータを利用しています。

- 地図データ © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors(ODbL)
- [Foursquare Open Source Places](https://opensource.foursquare.com/os-places/)(Apache License 2.0)
- [Wikipedia](https://ja.wikipedia.org/)(CC BY-SA)
- 各自治体のオープンデータ(各データの利用規約に従う)

ソースコードのライセンス:MIT(予定)
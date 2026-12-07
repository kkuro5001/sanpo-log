# 0031. CD の最後に、同じセルフホストランナーで自宅サーバーのコンテナを入れ替える

- 状態: 採用
- 日付: 2026-12-07(最初の案は 2026-11-30。Supabase ができるまで待ち、DB を Supabase にして書き直した)

## 背景

[ADR 0025](0025-ci-cd-with-github-actions.md) では、CD は GHCR にイメージを push するまでにして、自宅サーバーへの配置は後回しにした。その結果、次のことが起きた。

- CD が成功しても、サーバー(Proxmox の LXC 106。ランナーと同じマシン)ではコンテナが 1 つも動いていなかった(`docker ps` が空)。Cloudflare Tunnel の転送先(ポート 7878)で誰も待ち受けておらず、Cloudflare の画面には「Host Error」(502)が出た
- リポジトリ直下の `compose.yaml` は開発用で、どのポートも `127.0.0.1` だけで待ち受け、Web 版には `http://localhost:8081` の API の URL が焼き込まれ、CORS は `http://localhost:8787` だけを許可している。そのままトンネルの後ろに置いても、ブラウザから API に届かない

2026-11-30 の最初の案は、PostGIS も LXC 106 に立てる作りだった。しかし DB とログインはセルフホストの Supabase にまとめ、ランナー(106)とは分ける方針で([ADR 0011](0011-self-host-supabase.md))、106 のメモリにも余裕がない。そこで Supabase ができるまでマージを待った。Supabase は 2026-12-07 に LXC 107 に立て([ADR 0034](0034-run-supabase-in-dedicated-lxc-with-minimal-services.md))、API 用の読むだけのロール `sanpo_api` を作った([ADR 0035](0035-api-connects-to-supabase-with-read-only-role.md))。

前提:

- ランナーはサーバー上で 1 台だけ動いている。push に使った Docker と、本番のコンテナを動かす Docker は同じもの
- Cloudflare Tunnel の公開ホスト名は、すでにポート 7878 に向けて作ってある
- スポットは関西の PBF から手で Supabase に入れる([ADR 0030](0030-import-spots-from-kansai-pbf.md))。API は書き込まない

## 決定

**`deploy/compose.yaml`(自宅サーバー用の構成)を作り、`cd.yml` に `deploy` ジョブを足す。2 つのイメージの push が済んだら、同じランナーでそのコミットの SHA のイメージにコンテナを入れ替える。DB は持たず、Supabase につなぐ。**

### 構成(`deploy/compose.yaml`)

| サービス | 内容 |
|---|---|
| api | `ghcr.io/<owner>/sanpo-api:<SHA>`。ホストにポートを出さない。`DATABASE_URL` で Supabase の Supavisor(LXC 107 の 5432、セッションモード)に `sanpo_api` でつなぐ |
| web | `ghcr.io/<owner>/sanpo-web:<SHA>`。`${WEB_BIND:-127.0.0.1}:${WEB_PORT:-7878}` で待ち受ける。nginx が `/cells/` を api に転送する |

- **Web 版と API を同じオリジンで配る。** `frontend/nginx.conf` に `/cells/` を `api:8080` へ転送する設定を足した。トンネルの転送先は Web 版の 1 つだけでよく、CORS の設定も要らない。Web 版に焼き込む `SANPO_API_BASE_URL` には公開する URL を設定する(アプリは `baseUrl.resolve('/cells/...')` で組み立てるので、パスを付けずにオリジンだけを書く)
- nginx は api の名前を要求のたびに Docker の DNS(`127.0.0.11`)で引く。起動時に引くと、api がないとき(イメージを単体で動かしたとき)に nginx が起動しない
- 設定(DB の接続先・待ち受けるアドレスとポート)は、ランナーのユーザーのホームの `~/sanpo/deploy.env` に置く(雛形は `deploy/.env.example`)。ランナーの作業フォルダはジョブのたびに作り直されるので使わない。置き場所はリポジトリの Variables の `SANPO_DEPLOY_ENV_FILE` で変えられる
- **スキーマとスポットは CD では流さない。** `sanpo_api` は読むだけで、表を作れない。Supabase に `postgres` で手で入れる

### `deploy` ジョブ(`cd.yml`)

1. `needs: publish`。main のとき(`workflow_run`、または main を選んだ `workflow_dispatch`)だけ動く
2. `deploy.env` がなければ、手順を示して失敗する
3. GHCR にログインする(サーバーにイメージが残っていないときに pull するため。ジョブの最後にログアウトされる)
4. `docker compose up -d --wait` で api・web を新しい SHA のイメージに入れ替える
5. web のコンテナの中から `/` と `/cells/xn0m7m/spots`(大阪駅のあたり)を取得し、nginx → API → Supabase までつながっていることを確かめる
6. タグのない古いイメージを消す(`docker image prune -f`)

あわせて `frontend/Dockerfile` で `nginx -t` を実行し、nginx の設定の書き間違いを CI のイメージのビルドで止める。

## 検討した選択肢

### どうやってサーバーに反映するか

| 選択肢 | 良い点 | 悪い点 |
|---|---|---|
| **同じランナーで `docker compose up -d`(採用)** | SSH の鍵も Tailscale も要らない。push に使ったイメージがサーバーの Docker にあるので、pull もほぼ要らない | ランナーと本番が同じマシンにあることが前提になる。ランナーを増やすと、どのマシンで動くかを決め直す必要がある |
| GitHub のホストランナーから SSH / Tailscale でサーバーに入る | ランナーと本番を分けられる | 鍵などの Secrets が要る。自宅サーバーに外から入る経路を作ることになる |
| Watchtower などで、サーバーが GHCR の `latest` を見張る | CD はそのまま | 反映がいつ行われたか、成功したかを Actions の画面で追えない |

### DB をどこに置くか

| 選択肢 | 良い点 | 悪い点 |
|---|---|---|
| **Supabase(LXC 107)につなぐ(採用)** | DB を 1 つにまとめられる。ランナーとメモリを取り合わない | 106 と 107 の間のネットワークに頼る。スキーマとスポットを手で入れる |
| 106 に PostGIS を立てる(最初の案) | CD でスキーマとスポットまで流せる | Supabase と DB が 2 つになる。106 のメモリが足りない |

### API をどう公開するか

| 選択肢 | 良い点 | 悪い点 |
|---|---|---|
| **Web 版の nginx が `/cells/` を api に転送する(採用)** | トンネルの公開ホスト名が 1 つでよい。CORS が要らない | API を増やすたびに nginx に転送するパスを足す。Android 版も同じ URL を使うことになる |
| API に別のホスト名(例 `api.<ドメイン>`)を付ける | Web 版と API を独立して扱える | トンネルに公開ホスト名を 2 つ作り、CORS に Web 版のオリジンを書く必要がある |
| `/api/` の下にまとめて転送する | API を増やしても nginx を変えなくてよい | アプリが `resolve('/cells/...')` でパスを組み立てているので、アプリの変更が要る |

## 結果

### 良くなること

- main にマージすれば、CI → イメージの push → サーバーの入れ替えまで自動で進む。どのコミットが動いているかは、コンテナのイメージのタグ(SHA)でたどれる
- トンネルの転送先は `http://localhost:7878`(cloudflared が同じサーバーにある場合)の 1 つでよい

### 課題として残ること

- **スキーマの移行の仕組みがない。** 表や列を変えるときは、Supabase に変更の SQL を手で流す
- 入れ替えの間(数秒)、Web 版がつながらない。失敗したときに前のイメージへ自動で戻す処理はない(前の SHA を `workflow_dispatch` で選び直すか、サーバーで `IMAGE_TAG` を指定して起動し直す)
- Supabase の DB のバックアップがない
- `deploy.env` は手で作る
- ランナーが 1 台であることに頼っている。増やすときは、配置するマシンにだけラベル(例 `deploy`)を付けて `runs-on` で指定する
- Web 版の API の URL はビルド時に焼き込むため、`SANPO_API_BASE_URL` を変えたら CD を動かし直す。未設定のときはアセットのスポットを使うので、サイトは表示される
- cloudflared は compose に入れていない。今はサーバーに別に入れたものを使う

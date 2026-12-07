# week10

開発 10 週目の作業メモ。

## 2026-12-07(ランナーのフックの確認、Supabase を立てる)

### やったこと
- PR #27 の CI(`pull_request`、5 ジョブ)、main の CI(`push`、5 ジョブ)、CD(`workflow_run`、2 ジョブ)で、ランナーのフックが自分のジョブを通すことを確かめた([ADR 0033](../adr/0033-block-fork-jobs-on-self-hosted-runner.md))
- Proxmox の空きを作った。停止中のコンテナ 200・300 をバックアップ(`vzdump`、zstd)してから消し、301 は消した。`local-lvm` の使用率は 79.6% → 69.3%、空きは約 29GB → 約 43GB
- 専用の LXC 107(`supabase`、192.168.11.34)を作り、Docker で Supabase を立てた。使う 7 つの部品だけを起動した([ADR 0034](../adr/0034-run-supabase-in-dedicated-lxc-with-minimal-services.md))
- PostGIS を `extensions` に入れ、`backend/db/init/` と同じ表を作って RLS をかけ、`data/import_spots.py --region` で作った関西のスポットを入れた。62,561 件・マス目 101,657 件で、PC の DB と同じ件数
- アプリ用の鍵(anon キー)で REST API から `spots` を読むと `[]`、書き込むと `401` になり、RLS で閉じていることを確かめた

### わかったこと・ハマったこと
- Supabase の公式の構成は、入口が Kong から Envoy に替わり、鍵を作るスクリプト(`utils/generate-keys.sh`)が同梱されるようになっていた。スクリプトは作った鍵を画面に出すので、`> /dev/null` で止めた
- `run.sh start` は全部の部品を起動するので使わず、`docker compose up -d` に部品の名前を並べた
- 起動直後のメモリは約 0.8GB、ディスクは 8.6GB(イメージを含む)
- フォークの PR を断る動きは、サーバーではまだ試していない

### 次にやること
- Go の API 専用の、弱い権限の DB ユーザーを作る
- 配置のブランチ(`chore/deploy-home-server`)を Supabase につなぐように直してマージする
- Supabase の DB のバックアップの仕組みを決める

## 2026-12-07(API 専用の DB ロール)

### やったこと
- Supabase に、スポットの表を読むことだけができるロール `sanpo_api` を作った。RLS は外さず、このロールにだけ読むポリシーを足した([ADR 0035](../adr/0035-api-connects-to-supabase-with-read-only-role.md))
- 本番と同じ Supavisor 経由でつなぎ、62,561 件読めること、`ST_DWithin` が使えること(大阪駅付近 1km で 537 件)、削除が `permission denied` で断られることを確かめた

### わかったこと・ハマったこと
- RLS をかけた表は、持ち主以外のロールには、ポリシーがなければ 1 行も見えない。権限(`GRANT`)とポリシーの両方が要る
- Supavisor を通すときのユーザー名は `ロール名.<POOLER_TENANT_ID>`
- コマンドを Proxmox 本体で実行してしまい、`docker: command not found` になった。Supabase の作業は `pct enter 107` で中に入ってから行う

### 次にやること
- 配置のブランチ(`chore/deploy-home-server`)を、`sanpo_api` で Supabase につなぐように直してマージする
- Supabase の DB のバックアップの仕組みを決める

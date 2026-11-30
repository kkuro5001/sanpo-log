# week09

開発 9 週目の作業メモ。

## 2026-11-30(GitHub Actions で CI/CD、セルフホストランナー)

### やったこと
- 空だった `.github/workflows/ci.yml`・`cd.yml` を書いた([ADR 0025](../adr/0025-ci-cd-with-github-actions.md))
  - `ci.yml`: プルリクエストと main への push で動く。frontend(drift の生成コードの差分チェック、`flutter analyze`、`flutter test`)、backend(PostGIS をサービスで起動してスキーマを流し、`gofmt`・`go vet`・`go test`。DB を使うテストも動く)、docker(api / web / seed のイメージをビルドするだけ)
  - `cd.yml`: main で CI が成功したら、`ghcr.io/<owner>/sanpo-api`・`sanpo-web` に SHA と `latest` のタグで push する。Web 版の API の URL はリポジトリの Variables `SANPO_API_BASE_URL` から渡す
- すべてのジョブを自宅サーバー(Linux)のセルフホストランナーで動かすようにした(`runs-on: [self-hosted, linux]`)。マシンに状態が残る前提で書き方を変えた
  - Flutter・Go はランナーのツールキャッシュに残すので、GitHub のキャッシュは使わない(`cache: false`)
  - CI の PostGIS はホストの空いているポートに出し、サーバーの本番の DB とぶつけない。スキーマは DB のコンテナの psql で流す(サーバーに psql を入れない)
  - イメージは `setup-buildx-action` を使わずサーバーの Docker でビルドし、層のキャッシュを CI と CD で使い回す
  - README のセットアップに「4. CI/CD(セルフホストランナー)」としてランナーの用意の手順を足した
- 自宅サーバー(Debian 13 / x86_64)にランナー `sanpo` を登録し、サービスとして常駐させた。ラベルは `self-hosted`・`Linux`・`X64`・`flutter`。Flutter を使うジョブ(`frontend` と web のイメージ)は `runs-on: [self-hosted, linux, flutter]` にした
- ローカルで確かめたこと: `dart run build_runner build` のあとに生成コードの内容の差分なし、`flutter analyze` 問題なし、`flutter test` 全 100 件が通る、`go vet` / `gofmt -l` 問題なし、`go test ./...` が通る(DB なし)。ワークフローの YAML が読めることを確かめた
- README のディレクトリ構成と CLAUDE.md の構成表の「雛形のみ」を更新した

### わかったこと・ハマったこと
- この PC は `core.autocrlf=true` のため、build_runner で作り直すと生成コードが LF になり、内容が同じでも作業ツリー上は「変更あり」に見える。CI(Linux)のチェックアウトは LF なので、CI の `git diff --exit-code` では内容の差分だけを見ることになる
- サービスのポート(`job.services.db.ports`)は `job` コンテキストなので、ジョブ単位の `env` では使えない。`go test` のステップの `env` に書いた
- ジョブコンテナ(`container:`)で Flutter のイメージを使うと SDK を入れずに済むが、中で root として動くため、作業フォルダに root のファイルが残り、次の checkout で消せずに失敗することがある(セルフホストでよく知られた問題で、今回試したわけではない)。セルフホストではホストで動かすことにした
- リポジトリは非公開なので、フォークからのプルリクエストのコードがサーバーで動く心配は今はない。公開にするときは見直す
- サーバーは root でログインする Debian の最小構成で `sudo` がなかった。`./config.sh` は root では `Must not run with sudo` で止まるので、root で展開したフォルダを gh-runner に `chown` してから `su - gh-runner` で登録した。`./svc.sh install` / `start` は root で行う
- `./config.sh` の最初の質問はランナーの「グループ」で、名前ではない。ここに名前を入れると、そのグループがないため止まる
- 最初の CI では、frontend が `jq not found`(`subosito/flutter-action` が使う)で、web のイメージが `no space left on device` で落ちた。サーバーは Proxmox の LXC(コンテナ 106)で、ディスクが 10 GB しかなかった
  - ディスクがある local-lvm(thin プール)は使用率 85% で、割り当ての合計がプールより大きかった。ここで広げるといっぱいになったときに他の VM も巻き込むので、コンテナ 106 のディスクを `local`(`/var/lib/vz`)に移して 30 GB にした(`pct move-volume` → `pct resize`)
  - 4 TB のディスク(`sdb`)は NAS の VM にディスクごと渡しているので使わなかった
- ディスクを広げたあとは、web のイメージの `Compiling lib/main.dart for the Web...` で 11 分止まり、ランナーのサービスごと OOM killer に止められた(`Failed with result 'oom-kill'`)。コンテナ 106 のメモリが 512 MB しかなかった。`pct set 106 --memory 4096 --swap 2048 --cores 4` で増やすと(LXC は再起動なしで効く)、web のイメージは 1 分、frontend は 3 分で通った
  - OOM で止められたランナーは自動では起動し直さない(`no retry needed`)。`./svc.sh start` で起動し直した
- `./svc.sh start` を実行するまでは、GitHub の画面ではランナーが `offline` に見える
- `workflow_run` で動く CD は main にある `cd.yml` を使うので、ブランチ上での変更はマージするまで試せない
- actionlint での検査は、この環境でツールを取得できなかったため行っていない。最初の実行結果で確かめる

### 次にやること
- マージ後に CD が GHCR に push できるかを確かめる(プルリクエストの CI はセルフホストランナーで全ジョブが通った)
- コンテナ 106 の元のディスク(local-lvm の `unused0`)を消す
- ランナーが OOM などで止まったときに自動で起動し直すようにするか決める
- GHCR のパッケージの公開範囲を決める(非公開ならサーバーで `docker login ghcr.io` が要る)
- `deploy/`(自宅サーバー用の compose)を作り、GHCR のイメージを pull して動かす。反映を同じランナーで自動化するかは別に決める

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

## 2026-11-30(常に記録する)

### やったこと
- 記録をボタンで切り替えるのをやめ、常に記録するようにした([ADR 0026](../adr/0026-record-always-with-quiet-notification.md)、features 2-1)
  - アプリを開いたときに記録していなければ自動で始める(`autoStartRecordingProvider`)。始められなかったときだけ地図画面に「記録を始める」ボタンを出す。記録中は「● 記録中(N 点)」を小さく出すだけにし、止めるボタンはなくした
  - Android の通知は、重要度を最小にした新しいチャンネル `walk_recording_always` にした。音・振動・状態バーのアイコンなしで、ロック画面では隠す。「記録を終える」ボタンと、点ごとの文言の書き換えはやめた
  - 3 分点が届かなければ、測位を控えめな設定(`medium`・1 分・50m)に切り替え、点が届いたら元の設定(高い精度・5 秒・5m)に戻す(`RecordingSession`・`PositionPower`)
  - 日付(現地時刻)が変わったら、今の軌跡を前の点の時刻で閉じ、新しい軌跡に保存する。Android の裏の処理は新しい ID をサービスのデータに保存し直し、画面には `RecordingTrackChanged` で知らせる
  - 「振り返り」タブを開くたびに振り返りのデータを読み直すようにした(記録中の軌跡に点が増え続けるため)
- テストを足した:控えめな測位への切り替えと戻り、日をまたいだときの軌跡の分け方、アプリを開いたときの自動の開始(続いていれば始めない・失敗したらやり直さない)。`flutter analyze` 問題なし、`flutter test` 全 107 件が通る
- spec(features 2-1・screens・logic 5-2)を更新し、ADR 0015・0018 の状態に 0026 での変更を書いた

### わかったこと・ハマったこと
- Android では、通知なしにバックグラウンドで細かく測位し続ける方法はない。フォアグラウンドサービスには通知が要る。「常に許可」だけで裏で測位すると、OS に 1 時間に数回ほどに絞られ、道筋が描けない。通知は消さずに目立たなくする方にした(Android 13 以降は利用者がスワイプで消せ、消してもサービスは続く)
- 通知チャンネルの重要度は、一度作るとアプリから変えられない。重要度を下げるには、別の ID のチャンネルを作る必要がある
- 端末を起動したときに位置情報のフォアグラウンドサービスを自動で始めるには、Android 14 以降は「常に許可」が要る。今回は求めず、再起動後は次にアプリを開いたときに始まるようにした
- `distanceFilter`(5m)があるので、止まっている間は点が届かない。これを「止まっている」の判定にそのまま使えた

- 続けて、位置情報が「常に許可」なら、端末の再起動・アプリの更新のあとも裏から記録を再開するようにした(ADR 0026 に追記)
  - マニフェストに `ACCESS_BACKGROUND_LOCATION` を足し、記録用のサービスに `autoRunOnBoot`・`autoRunOnMyPackageReplaced` を付けた
  - 地図画面に「再起動後も記録する」の案内を出す(記録中で「常に許可」でないときだけ)。理由のダイアログ → 申請(geolocator の `requestPermission`。「使用中のみ」のときは「常に許可」を申請し、Android 11 以降は設定画面が開く)。許可されなければ設定画面を開く SnackBar を出す(`background_location.dart`)
  - テスト `background_location_prompt_test.dart` を足した。`flutter analyze` 問題なし、`flutter test` 全 113 件が通る
- Pixel 9a にデバッグ版を `adb install -r` で上書きで入れた(データを残すため。`flutter install` は入れ直す前にアンインストールすることがある)

### わかったこと・ハマったこと(続き)
- 前の版で記録中にアプリを上書きで入れると、flutter_foreground_task が `MY_PACKAGE_REPLACED` で記録用のサービスを裏から起動し直そうとし、Android に「裏から起動した位置情報のサービスは使えない」と断られていた(`Foreground service started from background can not have location/camera/microphone access`)。古い設定の通知が残ったままになったので、強制停止して起動し直した
- Pixel 9a の位置情報の権限が「今回のみ許可」(`ONE_TIME`)になっていた。この権限は、アプリを裏に回してしばらくすると取り消され、プロセスも止められる(`one-time permission revoked`)。常に記録するには「使用中のみ」以上が要る
- geolocator は、マニフェストに `ACCESS_BACKGROUND_LOCATION` があり、今が「使用中のみ」のときに `requestPermission` を呼ぶと「常に許可」を申請する。「拒否」のときは先に「使用中のみ」を申請するので、2 段階になる

### 次にやること
- Pixel 9a で「常に許可」にして、再起動のあとアプリを開かずに点が増えることを確かめる
- Android 実機で、一日中記録したときの電池の減り・控えめな設定から戻るまでに取りこぼす距離・日付の切り替えを確かめる(結果は experiments/ に書く)
- 記録を止める手段(一時停止・プライバシーゾーン 4-2)が要るか決める

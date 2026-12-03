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

## 2026-11-30(どこでもスポットを出す:サーバーがマス目をその場で取る)

### やったこと
- まだ取得していないマス目を頼まれたら、API サーバーが Overpass から取得して DB に保存してから返すようにした([ADR 0027](../adr/0027-fetch-spot-cells-on-demand-from-self-hosted-overpass.md))
  - `backend/internal/geohash/`: マス目の範囲(`Bounds`)と、座標からマス目(`Encode`)
  - `backend/internal/overpass/`: マス目の範囲で Overpass に問い合わせ、`data/overpass_probe.py`・`to_asset.py` と同じ基準でスポットにする
  - `backend/internal/service/`: 取得済みなら DB から返し、未取得なら取ってから返す。同じマス目の同時の問い合わせは 1 回にまとめ、Overpass へは同時に 1 本まで。アプリが待ちきれずに切っても取得は続ける
  - `backend/internal/repository/`: `IsCellFetched`・`ReplaceCell`。取得済みのマス目の表 `spot_cells`(`backend/db/init/002_spot_cells.sql`)
  - handler: 取得できなかったマス目は 503。取得先は `OVERPASS_URL`(`compose.yaml`・`.env.example`・`backend/.env.example`)
- 取得先にする関西の Overpass を、自宅サーバーで動かす compose を作った(`deploy/overpass/`)
- アプリの調査エリア(`SurveyArea`)をなくし、起動時の現在地(取れなければ `fallbackMapCenter`)を中心にスポットを探すようにした。`ApiSpotSource` の待つ上限を 10 秒から 35 秒にした
- テスト: Go は geohash・overpass・service・handler の 503・repository の `ReplaceCell`(DB を使う)を足した。Flutter は調査エリアのテスト 3 件を、現在地のテスト 2 件にした。`flutter analyze` 問題なし、`flutter test` 全 99 件、`go vet`・`go test ./...` が通る(DB を使うテストは、この PC で Docker Desktop が動いていなかったので未実行。CI で動く)
- docs: ADR 0027、[experiments/public-overpass-availability.md](../experiments/public-overpass-availability.md)、spec(features 1-1・1-5・5-3・5-6・5-7、data-model のサーバー側 `spot_cells`、screens)、README、CLAUDE.md

### わかったこと・ハマったこと
- 公開の Overpass API は不安定だった。overpass-api.de は満員で `502` を返し、「自動化された利用は自前で立てて」と案内していた。ほかの公開サーバーも応答なし・`504`・11 秒だった。最初はその場で公開の Overpass から取るつもりだったが、取得先を自宅の Overpass にした
- way・relation は代表点(center)で位置を決めるので、範囲で問い合わせると代表点が隣のマス目にあるもの(大きな公園など)も返る。代表点がそのマス目にあるものだけを保存し、隣のマス目は隣のほうで扱うようにした
- 自宅の Overpass は関西しか持たないので、関西の外は「0 件で取得済み」として残る。地域を広げたら `spot_count = 0` のマス目の記録を消す必要がある
- この PC は `core.autocrlf=true` なので、`gofmt -l` が CRLF のファイルをすべて挙げる。改行を LF にしてから確かめた
- main の作業ツリーに別の作業(常に記録する、ADR 0026 の予定)のコミット前の変更があったので、隣のフォルダの worktree(`../sanpo-log-spots`)で作業した。ADR の番号は 0026 を避けて 0027 にした

### 次にやること
- 自宅サーバーで `deploy/overpass/` を起動し、DB を作る時間・ディスク・メモリを測る。PC の API から `OVERPASS_URL` で呼び、1 マスの取得時間を測る
- 差分(`kansai/updates/`)での更新が回るかを確かめ、Overpass のイメージの版を固定する
- API・DB を自宅サーバーに移す(`deploy/` の残り)
- 歩いて離れたときに、スポットを探す中心を動かす(進行方向の先読みと一緒に考える)

## 2026-12-03(Overpass の取得先の既定をなくし、docs の誤りを直す)

### やったこと
- 本物の Overpass(maps.mail.ru)から 1 マスを取得し、クエリと変換が動くことを確かめた(27 件、14.3 秒。[実験](../experiments/public-overpass-availability.md))
- `OVERPASS_URL` の既定(公開の overpass-api.de)をなくした。未設定なら取りに行かず、DB にある分だけを返し、1 件もなければ 503 にする([ADR 0028](../adr/0028-do-not-query-overpass-unless-configured.md))。`service`・`config`・`cmd/server`・`compose.yaml`・`.env.example` を変え、テストを 1 件足した
- docs を直した: 自宅の Overpass を使っているように読める記述に「まだ起動していない」と書いた。実験の記録の、推測で書いた時刻と、実際と違うクエリの説明を直した

### わかったこと・ハマったこと
- 本物の Overpass から一度も取れていないまま PR #18 をマージしていた。偽の応答を使うテストでは、クエリの文法の誤りは見つからない。外部の API を使う変更は、マージの前に本物で 1 回確かめる
- PR #19 のマージ後、main の CI の `frontend (Flutter)` が 1 回落ち、CD が skipped になった
  - `sqlite3` パッケージがビルド時に GitHub から `libsqlite3.x64.linux.so` をダウンロードするところで、TLS の接続に失敗していた(`HANDSHAKE_FAILURE_ON_CLIENT_HELLO`)。テストは始まっていない
  - コードを変えずに落ちたジョブだけやり直すと通り、CD も動いて GHCR に push できた。一時的な通信の不調と見ているが、根本の原因は特定していない

### 次にやること
- 自宅サーバーで `deploy/overpass/` を起動し、API から 1 マス取れることを確かめる
- CI の SQLite のダウンロードがまた失敗するようなら、ライブラリをランナーに残して毎回ダウンロードしない形を検討する

## 2026-12-03(Flutter が変わっていなければ CI の Flutter のジョブを飛ばす)

### やったこと
- `ci.yml` に `changes` ジョブを足し、`frontend/` と `ci.yml` が変わっていなければ `frontend (Flutter)` と `docker (web)` を飛ばすようにした([ADR 0029](../adr/0029-skip-flutter-ci-when-unchanged.md))

### わかったこと・ハマったこと
- main で直前のコミットと比べると、落ちた Flutter の変更を確かめないまま CD が動くことがある。最後に CI が成功したコミットと比べることにした

### 次にやること
- マージしたあと、docs だけの変更で実際に飛ぶことを確かめる

## 2026-12-03(スポットは PBF から取り込む方針に変える)

### やったこと
- 自宅の Overpass を立てるのをやめ、関西の PBF から抜き出して DB に入れる方針にした([ADR 0030](../adr/0030-import-spots-from-kansai-pbf.md))。spec・README・CLAUDE.md を合わせた
- DB とログインは、セルフホストした Supabase のまま([ADR 0011](../adr/0011-self-host-supabase.md))。ランナー用のコンテナとは分ける

### わかったこと・ハマったこと
- Supabase の公式の目安は、最小でメモリ 4GB・SSD 40GB、推奨でメモリ 8GB 以上・SSD 80GB 以上。ランナー用のコンテナ(4GB・30GB、CI と共用)とは分けることにした

### 次にやること
- 関西の PBF から抜き出し、時間・メモリ・件数を測る
- 今の PostGIS に取り込み、3 か所以外のスポットがアプリに出ることを確かめる
- Proxmox 本体の空きを見て、Supabase を置く場所を決める

## 2026-12-03(関西の PBF からの抜き出しを測る)

### やったこと
- 調査用の `data/pbf_probe.py` を書き、関西の PBF(357MB)から 62,561 件を抜き出した。PC で 118 秒、メモリは最大 266MB([実験](../experiments/kansai-pbf-extraction.md))
- 以前に Overpass で取った 3 か所と比べ、595 件中 592 件が一致した。なくなった 3 件は OSM 側の変更だった
- PR #22(docs だけ)で、`frontend (Flutter)` が PR でも main でも飛ぶことを確かめた(ADR 0029)

### わかったこと・ハマったこと
- way・relation は範囲の四角形の中心を使うと、Overpass の `center` と同じ座標になる
- PBF のダウンロードは約 16 分かかった。途中で切れても続きから取れるようにし、MD5 を確かめる

### 次にやること
- 抜き出した結果を今の PostGIS に入れる。0 件のマス目を取得済みにする範囲と、消えたスポットの扱いを決める
- 自宅サーバーで時間とメモリを測る

## 2026-12-03(関西のスポットを DB に入れる仕組み)

### やったこと
- `data/import_spots.py` に `--region` を足した。境界の内側のマス目を 0 件のものも含めて取得済みにし、OSM から消えたスポットを消す([ADR 0032](../adr/0032-mark-region-cells-and-delete-missing-spots.md))
- PC の PostGIS に投入した。595 件 → 62,561 件、2〜3 秒。API で京都・奈良・神戸・和歌山のスポットが返ることを確かめた([実験](../experiments/kansai-pbf-extraction.md))
- DB を使わずに確かめた: 境界の内側のマス目は 101,657(うち 0 件 89,650)、その中のスポットは 62,393 件。梅田・京都駅・和歌山駅は内側、名古屋駅・岡山駅・東京駅は外側。`seed` が出す SQL は変更前と同じ

### わかったこと・ハマったこと
- 先にバックアップ(pg_dump)を取り、試験用の DB で 2 回流して、件数の食い違いがないことと、2 回目に何も変わらないことを確かめてから、本番に入れた
- Docker Desktop は、起動した直後は API が 500 を返す。少し待つと使える

### 次にやること
- 新しい版のアプリで、3 か所以外のスポットが出ることを見る
- 自宅サーバーの DB(Supabase)に同じ手順で入れる

## 2026-12-03(公開リポジトリのランナーを守る、ブランチの整理)

### やったこと
- リポジトリが公開だと気づき、フォークからのジョブが自宅サーバーで動かないようにした([ADR 0033](../adr/0033-block-fork-jobs-on-self-hosted-runner.md))。承認の設定を全員必須に変え、ジョブ開始フックと `ci.yml` の条件を足した
- マージ済みのブランチを、GitHub から 23 本、手元から 24 本消した。PR をマージしたら GitHub のブランチが自動で消える設定もオンにした
- 自宅サーバーへの配置(`chore/deploy-home-server`)は、Supabase ができてから接続先を合わせてマージすることにした。DB を 2 回立てないため

### わかったこと・ハマったこと
- `ci.yml` の条件は、プルリクエストの中で書き換えられるので防御にならない。サーバー側で断る必要がある

### 次にやること
- 自分の PR の CI と、マージ後の CD が、フックを置いたあとも動くことを確かめる

## 2026-12-03(ランナーのフックを設置)

### やったこと
- コンテナ 106 にジョブ開始フックを置いた。持ち主は root で、ランナーのユーザーは書き換えられない
- CI を手で動かし(`workflow_dispatch`)、6 ジョブすべての前にフックが動き、CI が通ることを確かめた

### わかったこと・ハマったこと
- フックを置いたあとに確かめたのは `workflow_dispatch` だけ。フォークの PR を断る動きは、PC で試しただけで、サーバーでは試していない
- 再起動前のランナーのメモリの最大は 3.8GB だった(コンテナは 4GB。ファイルのキャッシュを含むことがある)。106 に Supabase や DB を足さない方針の裏づけになる

### 次にやること
- 自分の PR(`pull_request`)と CD(`workflow_run`)で、フックが通すことを確かめる

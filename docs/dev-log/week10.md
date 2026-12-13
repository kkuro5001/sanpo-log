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

## 2026-12-07(自宅サーバーへの配置を Supabase につなぐ)

### やったこと
- 11-30 に作って待たせていた配置の作業(`chore/deploy-home-server`)を、最新の main から切ったブランチに移し、DB を Supabase にして書き直した([ADR 0031](../adr/0031-deploy-to-home-server-from-cd.md))
  - `deploy/compose.yaml` から db と seed を外し、api は `DATABASE_URL` で Supabase の Supavisor に `sanpo_api` でつなぐ
  - `cd.yml` の `deploy` ジョブから、DB の起動・スキーマ・スポットの投入を外した。`sanpo_api` は読むだけなので、どれもできない
  - 動作確認のマス目を `xn76ur`(東京。今の API では 503)から `xn0m7m`(大阪駅のあたり)に変えた
  - ADR の番号は、main の 0027 と重なっていたので 0031 にした
- `frontend/nginx.conf`(`/cells/` を api に転送)と `frontend/Dockerfile`(`nginx -t`)は 11-30 のまま持ってきた
- README の「4. 自宅サーバーでの公開運用」に、`deploy.env` をパスワードを画面に出さずに作る手順(Proxmox 本体で `pct exec`)を書いた。CLAUDE.md の構成表、`docs/spec/data-model.md`、ADR 0025 の状態も更新した
- 確かめたこと: `cd.yml` と `deploy/compose.yaml` が YAML として読めること。この PC は Docker が止まっていたので、`docker compose config` と nginx の検査は CI と最初の CD で確かめる

### わかったこと・ハマったこと
- `deploy` ジョブは `workflow_run` で動く `cd.yml` の中にあるので、ブランチの上では試せない。初めて動くのはマージしたあと
- cloudflared は 106 ではなく、LXC 600 で動いていた。Cloudflare からの通信は 600 の Nginx Proxy Manager がホスト名で振り分けていて、`sanpo.kkuro.com` の転送先は `192.168.11.33:8787`(開発用の compose の Web 版のポート)のままだった。11-30 の「Host Error」の原因はこれと考えられる。106 の `deploy.env` の `WEB_BIND` を 106 の LAN の IP(192.168.11.33)にし、Nginx Proxy Manager の転送先のポートを 7878 に変えた
- GitHub の Variables の `SANPO_API_BASE_URL` を `https://sanpo.kkuro.com` にした
- サーバーで確かめたこと: 106 から 107 の 5432 に届く。106 の `~/sanpo/deploy.env`(gh-runner だけが読める)を、パスワードを画面に出さずに Proxmox 本体の `pct exec` で作った

### 次にやること
- マージ後の CD で `deploy` ジョブまで通るか、Cloudflare 経由で開けるかを確かめる
- Supabase の DB のバックアップの仕組みを決める

## 2026-12-10(振り返りの再生をすべての点でつなぐ)

### やったこと
- 実機で見返すと、精度の悪い点が多く、再生で線が出なかった。精度 30m より悪い点はノイズとして外すので、2 点以上つながらないと線が 1 本もできず、再生の時間も 0 になっていた
- 再生では、精度に関係なく記録したすべての点を時刻の順につなぎ、ノイズを除いた線の下に細く薄く描くようにした([ADR 0036](../adr/0036-replay-with-all-recorded-points.md))。再生の時間・「始」「終」・地図を合わせる範囲も、すべての点で決める
- 常に記録するので、散歩の中で 5 分より長く点が来なかった間は、再生の時間から飛ばすようにした(`replayMaxPause`)
- テスト: `replay_test.dart` に飛ばす間のテスト、`history_screen_test.dart` に「精度の悪い点しかなくても再生する」テストを足し、層の数が変わったテストを直した。`flutter analyze` と `flutter test`(114 件)が通った

### わかったこと・ハマったこと
- 止まっている間の控えめな測位は 1 分おきなので、飛ばす間を 1 分にすると、その間の再生が一瞬で終わってしまう。5 分にした

### 推測で決めたこと(確かめていない)
- 精度が悪かった原因(控えめな測位のままだったのか、屋内だったのか)は、実機の DB を見ていないので分からない
- 薄い線の濃さ(不透明度 0.45)と太さ(3)は、実機で見ていない

### 次にやること
- 実機で再生を見て、線の見え方と飛ばす間の長さを確かめる
- 端末内 DB を取り出し、精度の分布を調べる(`data/inspect_tracks_db.py`)

## 2026-12-11(今後の機能のメモ)

### やったこと
- 実装はせず、次の 3 つを `docs/spec/features.md` に未着手(⬜)・優先度 Must の機能として書いた
  - 6-1: 地図の表示をすべて Google マップにする。google_maps_flutter に置き換えるか、flutter_map のままタイルだけ Map Tiles API にするかは未定
  - 1-10: 向いている方向のおすすめだけを表示するかを切り替えられるようにする
  - 1-11: 範囲内のスポットを地図に出すのではなく、おすすめのスポットを 1 つだけ提案するボタン

### わかったこと・ハマったこと
- 地図は今 flutter_map と OpenStreetMap の公式タイルを使っている。Google マップにするには API キーと課金の設定が要る。時刻で色を変える線は、google_maps_flutter では作り直しになる

### 次にやること
- Google マップへの切り替え方式を決め、ADR に書く
- 1-11 の 1 か所の選び方(距離・方向・カテゴリなど)を決める

## 2026-12-11(記録の精度が悪かった原因)

### やったこと
- 端末内 DB を取り出して調べると、点はほぼ 3 分おき、精度は中央値 100 m だった。位置情報の権限が「アプリの使用中のみ」で、「常に許可」になっていなかった
- 「常に許可」にして 19 分歩くと、点は 5 秒おき、精度は中央値 8 m、すべての点が 30 m 以内になった([実験](../experiments/android-track-data.md))
- 新しい版を `adb install -r` で入れたあと、アプリを開くまでの約 23 時間、記録が止まっていた。その間の 2 日分の散歩は記録されていない

### わかったこと・ハマったこと
- 常に記録する作りでは「常に許可」が事実上必須。許可がなくても何も言わずに粗い記録を続けていたので、気づけなかった
- アプリを上書きすると記録のサービスも止まり、アプリを開くまで再開しない。入れたあとにアプリを開くよう案内していなかった

### 次にやること
- 「常に許可」がないときに、地図の画面で知らせ、設定を開けるようにする
- アプリを更新したあと、自動で記録を再開する

## 2026-12-11(「常に許可」でないときの警告)

### やったこと
- 地図画面の「再起動後も記録する」の案内を、「画面を消すと記録が粗くなります」の警告(警告の色とアイコン)に変えた。ダイアログも、使用中のみでは画面を消している間の記録が粗くなること、再起動・更新のあと止まることを説明する文にした([ADR 0037](../adr/0037-warn-when-location-is-not-always-allowed.md))
- 実機で「使用中のみ」では点が約 3 分おき・精度 100 m ほどになり、「常に許可」で 5 秒おき・8 m になった結果に合わせた。「許可しなくても記録できる」という説明は消した
- `flutter analyze` と `flutter test`(114 件)が通った

### 推測で決めたこと(確かめていない)
- 警告の色・文言の長さで、地図画面の表示が崩れないかは実機で見ていない

- 「常に許可」のまま、この版を `adb install -r` で上書きし、アプリを開かずに 90 秒待った。上書きの約 2 秒後に、Android が更新の知らせ(flutter_foreground_task の受信側)でアプリを起動し、記録のサービスが裏から始まり(`Background started FGS: Allowed`)、測位が続いていた。前回止まったのは「常に許可」がなかったためで、更新のあとに再開する作り(`autoRunOnMyPackageReplaced`)はそのままで足りた
- 途中で PC の C ドライブの空きが 0 になり、ビルドが失敗した。`flutter clean` で 2 つの作業フォルダの `build` を消して空けた(Docker のデータが 62GB ある)

### 次にやること
- 端末の再起動のあとに、裏から記録が再開するかを確かめる

## 2026-12-13(Android の地図を Google マップにする)

### やったこと
- Google Maps Platform の料金を確かめた。Maps SDK for Android はマップ ID を使わなければ無料で上限なし、Web の Maps JavaScript API は月 1 万回まで無料。API キーを作り、Maps SDK for Android と Android アプリ(パッケージ名・デバッグ版の署名の SHA-1)で制限した
- 地図を共通の部品 `SanpoMap`(`frontend/lib/core/map/`)にまとめ、Android・iOS は google_maps_flutter、Web は今までの flutter_map で描くようにした。ホーム画面・振り返り画面とも、この部品に線・円・印を渡す形に変えた([ADR 0038](../adr/0038-show-maps-with-google-maps-on-mobile.md))
- API キーは Git に入らない `frontend/android/local.properties` の `MAPS_API_KEY` から、ビルドのときに `AndroidManifest.xml` に入れる。デバッグ版の APK の manifest にキーが入ることを確かめた
- `flutter analyze` は指摘なし、`flutter test` は 118 件すべて通過(地図の部品のテスト 4 件を追加。画面のテストは地図を OSM に差し替えて、今までどおり flutter_map のレイヤーを確かめる)

### わかったこと・ハマったこと
- Google マップの線の太さは端末のピクセルで決まる。flutter_map と同じ太さにするには、画面の倍率をかける
- Google マップの印は画像で渡すしかない。丸と文字・アイコンを Canvas で描いて PNG にした
- `local.properties` の最後に改行がないと、行を書き足したときに前の行とつながってしまう

### 次にやること
- Pixel 9a に入れて、見た目・線の太さ・印の大きさ・カメラの合わせ方を確かめる
- Google のお店のアイコンとスポットの印が重なって見づらければ、地図のスタイルで調整する

## 2026-12-14(測位が止まっても記録を続ける)

### やったこと
- 12/12・12/13 の記録がなかった原因を調べた。`adb shell dumpsys activity exit-info` で、12/11 の夜に記録が終わり、翌日の未明に OS がメモリ不足でプロセスを止めたときには、記録のサービスはもう動いていなかったことがわかった。利用者はそのころ位置情報を一瞬オフにしていた
- 測位でエラーが出たら記録を終える作りだったので、記録を終えずに 30 秒〜5 分の間を空けて測位をやり直すように変えた([ADR 0039](../adr/0039-retry-location-instead-of-ending-recording.md))。Android では、最後に止まった時刻と理由をサービスのデータに残す
- `flutter analyze` は指摘なし、`flutter test` は 116 件すべて通過(やり直しのテストを追加し、記録を終えることを確かめていたテストを書き換えた)

### わかったこと・ハマったこと
- 常に記録する作りでは、位置情報を一瞬切るだけで記録が終わり、アプリを開くまで何日も止まっていた
- 止まった理由はログに残っていなかった。端末に理由を残すようにした

### 次にやること
- 実機で、位置情報をオフ → オンにして記録が続くことを確かめる

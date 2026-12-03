#!/usr/bin/env bash
# セルフホストランナーのジョブ開始フック。他人のフォークから来たジョブを、サーバー側で断る(docs/adr/0033)。
#
# このリポジトリは公開なので、誰でもフォークからプルリクエストを出せる。ci.yml の条件は、プルリクエストの中で
# 書き換えられるので防御にならない。このスクリプトはサーバーに置くので、プルリクエストからは変えられない。
# 0 以外で終わると、ランナーはそのジョブを実行しない。
#
# 通すもの: このリポジトリの push・workflow_dispatch・workflow_run と、このリポジトリのブランチからの pull_request。
# それ以外(フォークからの pull_request、知らないイベント、読めないとき)はすべて断る。
#
# 使い方(サーバーの root で。リポジトリのファイルを直したら置き直す):
#   install -o root -g root -m 755 job-started.sh /usr/local/lib/sanpo-runner/job-started.sh
#   ランナーのフォルダの .env に次の 1 行を足し、ランナーを再起動する
#   ACTIONS_RUNNER_HOOK_JOB_STARTED=/usr/local/lib/sanpo-runner/job-started.sh
# 前提: jq
set -euo pipefail

allowed_repo="kkuro5001/sanpo-log"

deny() {
  echo "::error::このジョブは実行しません: $1"
  exit 1
}

[ "${GITHUB_REPOSITORY:-}" = "$allowed_repo" ] || deny "リポジトリが違う"

case "${GITHUB_EVENT_NAME:-}" in
  push | workflow_dispatch) ;;
  workflow_run)
    head=$(jq -r '.workflow_run.head_repository.full_name // empty' "${GITHUB_EVENT_PATH:-}") || deny "イベントを読めない"
    [ "$head" = "$allowed_repo" ] || deny "フォークの実行から起動された"
    ;;
  pull_request)
    head=$(jq -r '.pull_request.head.repo.full_name // empty' "${GITHUB_EVENT_PATH:-}") || deny "イベントを読めない"
    [ "$head" = "$allowed_repo" ] || deny "フォークからのプルリクエスト"
    ;;
  *) deny "許可していないイベント" ;;
esac
echo "ジョブを実行します(${GITHUB_EVENT_NAME})"

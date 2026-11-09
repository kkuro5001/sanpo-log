# スポットを DB に投入するためのイメージ(compose.yaml の seed サービス)。
#
# import_spots.py が出す SQL を psql で流すだけなので、Python(標準ライブラリのみ)と
# psql があればよい。スクリプトとアセットはイメージに入れず、実行時にマウントする。
#   docker compose --profile seed run --rm seed
FROM python:3.12-alpine
RUN apk add --no-cache postgresql17-client

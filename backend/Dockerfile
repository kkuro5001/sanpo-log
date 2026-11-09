# sanpo+ の API サーバー(cmd/server)のイメージ。
#
# リポジトリ直下の compose.yaml の api サービスがこれをビルドする。単体でも使える:
#   docker build -t sanpo-api backend
#   docker run --rm -p 8081:8080 -e DATABASE_URL=postgres://... sanpo-api
#
# 設定は環境変数で渡す(internal/config)。.env はイメージに入れない(.dockerignore)。

# --- ビルド ---
# go.mod の go 1.22.3 に合わせる
FROM golang:1.22.3-alpine AS build
WORKDIR /src

# 依存だけ先に取得し、ソースを変えたときにダウンロードをやり直さないようにする
COPY go.mod go.sum ./
RUN go mod download

COPY . .
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/server ./cmd/server

# --- 実行 ---
# ヘルスチェックに wget(busybox)を使うため、distroless ではなく alpine にしている
FROM alpine:3.20
RUN adduser -D -u 10001 sanpo
USER sanpo
COPY --from=build /out/server /usr/local/bin/server

ENV ADDR=:8080
EXPOSE 8080
HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 \
  CMD wget -qO- http://localhost:8080/healthz || exit 1
ENTRYPOINT ["server"]

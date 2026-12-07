# sanpo+ の Flutter アプリを Web 版としてビルドし、nginx で配るイメージ。
#
# リポジトリ直下の compose.yaml の web サービスがこれをビルドする。
# `flutter run -d chrome` と違い、ホットリロードはできない。コードを変えたら
# `docker compose up -d --build web` でビルドし直す。その代わり、ポートを使ったまま
# 残るプロセスや、PC の Flutter のバージョンに左右されずに起動できる。
#
# SANPO_API_BASE_URL はブラウザから見た API の URL。空ならアセットのスポットを使う。

# --- ビルド ---
# PC の Flutter(3.44.0 / Dart 3.12.0)と揃える
FROM ghcr.io/cirruslabs/flutter:3.44.0 AS build
WORKDIR /src

# 依存だけ先に取得し、ソースを変えたときにダウンロードをやり直さないようにする
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get

COPY . .
ARG SANPO_API_BASE_URL=
RUN flutter build web --release --dart-define=SANPO_API_BASE_URL=${SANPO_API_BASE_URL}

# --- 配信 ---
FROM nginx:1.27-alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
# 設定の書き間違いを、起動したときではなくビルド(CI)で止める
RUN nginx -t
COPY --from=build /src/build/web /usr/share/nginx/html
EXPOSE 80

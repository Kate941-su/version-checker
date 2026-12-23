# syntax=docker/dockerfile:1
# version_checker のサーバー（serve）を動かすイメージ。
#   docker compose up --build
# コンテナの中で動くので、調べるのは「このコンテナに入っているもの」になる（README の「Docker」）。

# Dart の版は .fvmrc の Flutter に入っている Dart と合わせる（fvm dart --version）
ARG DART_VERSION=3.14.0
ARG DEBIAN_VERSION=trixie

FROM dart:${DART_VERSION} AS build
WORKDIR /src
# ルートの pubspec.yaml は GUI（Flutter）に依存しているので、Dart だけの workspace を作る。
# pubspec.lock はそのまま使うので、残るパッケージの版はロックと同じになる。
RUN cat > pubspec.yaml <<'YAML'
name: version_checker_workspace
publish_to: none
environment:
  sdk: ^3.14.0
workspace:
  - packages/version_checker_protocol
  - packages/version_checker_core
  - packages/version_checker_cli
YAML
COPY pubspec.lock ./
COPY packages/version_checker_protocol/pubspec.yaml packages/version_checker_protocol/
COPY packages/version_checker_core/pubspec.yaml packages/version_checker_core/
COPY packages/version_checker_cli/pubspec.yaml packages/version_checker_cli/
RUN dart pub get
COPY packages/ packages/
RUN dart pub get --offline \
 && mkdir -p /out \
 && dart compile exe packages/version_checker_cli/bin/version_checker.dart -o /out/version_checker

FROM debian:${DEBIAN_VERSION}-slim
# ca-certificates: endoflife.date・crates.io・OSV に HTTPS でつなぐため
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --create-home --uid 10001 app \
 && mkdir -p /data && chown app:app /data
COPY --from=build /out/version_checker /usr/local/bin/version_checker
USER app
# 脆弱性の offline のデータ（--vulns offline --vulns-dir /data/osv）を置く場所
VOLUME ["/data"]
EXPOSE 8080
ENTRYPOINT ["version_checker"]
# コンテナの外から届くよう 0.0.0.0 で待ち受ける。外に開くときは VERSION_CHECKER_TOKEN を付ける
CMD ["serve", "--host", "0.0.0.0", "--port", "8080"]

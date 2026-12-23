# syntax=docker/dockerfile:1
# デモ用の client（agent）。BASE のイメージに CLI を入れ、登録して定期的に送る。
# compose.demo.yaml から使う。
ARG BASE=debian:trixie-slim
ARG DART_VERSION=3.14.0

FROM dart:${DART_VERSION} AS build
WORKDIR /src
# ルートの Dockerfile と同じく、GUI（Flutter）を外した workspace でビルドする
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
COPY packages/version_checker_protocol/ packages/version_checker_protocol/
COPY packages/version_checker_core/ packages/version_checker_core/
COPY packages/version_checker_cli/ packages/version_checker_cli/
RUN dart pub get --offline \
 && mkdir -p /out \
 && dart compile exe packages/version_checker_cli/bin/version_checker.dart -o /out/version_checker

FROM ${BASE}
# HTTPS（endoflife.date・crates.io・OSV）につなぐための証明書。入っていないイメージがある
RUN if command -v apt-get >/dev/null 2>&1; then \
      apt-get update && apt-get install -y --no-install-recommends ca-certificates \
      && rm -rf /var/lib/apt/lists/*; \
    fi
COPY --from=build /out/version_checker /usr/local/bin/version_checker
COPY deploy/admin/demo-client.sh /usr/local/bin/demo-client.sh
ENTRYPOINT ["/bin/sh", "/usr/local/bin/demo-client.sh"]

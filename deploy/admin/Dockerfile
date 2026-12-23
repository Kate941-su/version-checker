# syntax=docker/dockerfile:1
# admin（サーバー＋管理画面）のイメージ。ビルドはリポジトリのルートから:
#   docker compose -f deploy/admin/compose.yaml up --build
#
# Flutter の版は .fvmrc と合わせる（管理画面は Flutter Web でビルドする）。
ARG FLUTTER_VERSION=3.50.1
ARG DEBIAN_VERSION=trixie

FROM debian:${DEBIAN_VERSION}-slim AS build
ARG FLUTTER_VERSION
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils \
 && rm -rf /var/lib/apt/lists/*
RUN git clone --depth 1 --branch ${FLUTTER_VERSION} https://github.com/flutter/flutter.git /opt/flutter
ENV PATH=/opt/flutter/bin:/opt/flutter/bin/cache/dart-sdk/bin:$PATH \
    FLUTTER_SUPPRESS_ANALYTICS=true \
    PUB_CACHE=/opt/pub-cache
RUN flutter config --no-analytics >/dev/null && flutter precache --web --no-android --no-ios

WORKDIR /src
# 依存の解決（pubspec.lock の版のまま。ロックと違えば失敗する）
COPY pubspec.yaml pubspec.lock ./
COPY packages/version_checker_protocol/pubspec.yaml packages/version_checker_protocol/
COPY packages/version_checker_core/pubspec.yaml packages/version_checker_core/
COPY packages/version_checker_cli/pubspec.yaml packages/version_checker_cli/
COPY packages/version_checker_admin_server/pubspec.yaml packages/version_checker_admin_server/
COPY apps/admin_web/pubspec.yaml apps/admin_web/
RUN flutter pub get --enforce-lockfile

COPY packages/ packages/
COPY apps/admin_web/ apps/admin_web/
RUN mkdir -p /out \
 && dart compile exe packages/version_checker_admin_server/bin/server.dart -o /out/server \
 && cd apps/admin_web \
 && flutter build web --release --no-web-resources-cdn --no-source-maps \
 && cp -r build/web /out/web

FROM debian:${DEBIAN_VERSION}-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --create-home --uid 10001 admin
COPY --from=build /out/server /app/server
COPY --from=build /out/web /app/web
COPY packages/version_checker_admin_server/migrations /app/migrations
COPY packages/version_checker_admin_server/LICENSE /app/LICENSE
ENV ADMIN_HOST=0.0.0.0 \
    ADMIN_PORT=8080 \
    ADMIN_WEB_DIR=/app/web \
    ADMIN_MIGRATIONS_DIR=/app/migrations
USER admin
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s CMD ["/app/server", "healthcheck"]
ENTRYPOINT ["/app/server"]

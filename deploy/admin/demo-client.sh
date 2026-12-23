#!/bin/sh
# デモ用の client。初回に登録し、DEMO_INTERVAL 秒ごとに調べて admin に送る。
# 本物の端末では、これの代わりに version_checker agent install を使う。
set -u
: "${ADMIN_URL:=http://admin:8080}"
: "${ADMIN_ENROLL_TOKEN:?ADMIN_ENROLL_TOKEN を指定してください}"
: "${DEMO_INTERVAL:=300}"
: "${DEMO_VULNS:=off}"

# apt の「最新版」は前回の apt update の情報なので、最初に 1 回とっておく
if command -v apt-get >/dev/null 2>&1 && [ "$(id -u)" = 0 ]; then
  apt-get update -qq >/dev/null 2>&1 || echo "apt-get update に失敗しました（最新版がわからないまま続けます）"
fi

# デモはコンテナの中の docker のネットワークなので HTTP で送る（本番は HTTPS）
until version_checker enroll --to "$ADMIN_URL" --enroll-token "$ADMIN_ENROLL_TOKEN" --allow-http; do
  echo "admin にまだつながらないので 5 秒後に試し直します"
  sleep 5
done

while true; do
  version_checker report --vulns "$DEMO_VULNS" --jitter 30s || true
  sleep "$DEMO_INTERVAL"
done

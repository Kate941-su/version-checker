#!/bin/sh
# PostgreSQL の初回起動のときに 1 回だけ動く（/docker-entrypoint-initdb.d/）。
# admin のサーバーが使う、スーパーユーザーではない役割と DB を作る。
# スーパーユーザーには行単位セキュリティ（RLS）が効かないので、サーバーはこの役割でつなぐ。
set -eu
: "${ADMIN_DB_USER:?ADMIN_DB_USER を指定してください}"
: "${ADMIN_DB_PASSWORD:?ADMIN_DB_PASSWORD を指定してください}"
: "${ADMIN_DB_NAME:=version_checker}"
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
  --set=user="$ADMIN_DB_USER" --set=password="$ADMIN_DB_PASSWORD" --set=db="$ADMIN_DB_NAME" <<'SQL'
CREATE ROLE :"user" LOGIN PASSWORD :'password' NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
CREATE DATABASE :"db" OWNER :"user";
SQL

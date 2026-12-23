-- 最初の表。一度リリースしたら書き換えず、直すときは新しい番号のファイルを足す。
--
-- テナントの分け方: すべての表（tenants と schema_migrations を除く）に tenant_id を持たせ、
-- 行単位セキュリティ（RLS）で「接続に設定したテナント（app.tenant_id）」の行だけを読み書きできるようにする。
-- サーバーはトランザクションごとに set_config('app.tenant_id', ..., true) を呼ぶ。
-- FORCE をかけるので、表の持ち主の役割でも RLS は効く（スーパーユーザーと BYPASSRLS の役割だけは効かないので、
-- サーバーはそれらの役割では起動しない）。

CREATE TABLE tenants (
  id uuid PRIMARY KEY,
  name text NOT NULL,
  -- 報告が止まったとみなすまでの時間
  stale_after_hours integer NOT NULL DEFAULT 72 CHECK (stale_after_hours > 0),
  -- レポートを残す期間
  retention_days integer NOT NULL DEFAULT 90 CHECK (retention_days > 0),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE users (
  tenant_id uuid NOT NULL REFERENCES tenants (id) ON DELETE CASCADE,
  id uuid NOT NULL,
  email text NOT NULL,
  password_hash text NOT NULL,
  role text NOT NULL CHECK (role IN ('owner', 'admin', 'viewer')),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (tenant_id, id),
  UNIQUE (tenant_id, email)
);

CREATE TABLE sessions (
  tenant_id uuid NOT NULL,
  token_hash bytea PRIMARY KEY,
  user_id uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  FOREIGN KEY (tenant_id, user_id) REFERENCES users (tenant_id, id) ON DELETE CASCADE
);

CREATE TABLE enroll_tokens (
  tenant_id uuid NOT NULL REFERENCES tenants (id) ON DELETE CASCADE,
  id uuid NOT NULL,
  token_hash bytea NOT NULL UNIQUE,
  label text NOT NULL DEFAULT '',
  created_by text,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz,
  revoked_at timestamptz,
  used_count integer NOT NULL DEFAULT 0,
  last_used_at timestamptz,
  PRIMARY KEY (tenant_id, id)
);

CREATE TABLE devices (
  tenant_id uuid NOT NULL REFERENCES tenants (id) ON DELETE CASCADE,
  -- client が作った ID
  id uuid NOT NULL,
  token_hash bytea NOT NULL UNIQUE,
  hostname text NOT NULL,
  os text NOT NULL,
  os_version text NOT NULL DEFAULT '',
  agent_version text NOT NULL DEFAULT '',
  enrolled_at timestamptz NOT NULL DEFAULT now(),
  last_report_at timestamptz,
  last_report_id uuid,
  -- 最後のレポートの中身のハッシュ（調べた時刻を除く）。同じなら表を入れ替えない
  content_hash bytea,
  -- 一覧の並べ替えと絞り込みのため、最後のレポートの件数を持っておく
  package_count integer NOT NULL DEFAULT 0,
  outdated_count integer NOT NULL DEFAULT 0,
  eol_count integer NOT NULL DEFAULT 0,
  unknown_count integer NOT NULL DEFAULT 0,
  vuln_count integer NOT NULL DEFAULT 0,
  vuln_critical integer NOT NULL DEFAULT 0,
  vuln_high integer NOT NULL DEFAULT 0,
  vuln_medium integer NOT NULL DEFAULT 0,
  vuln_low integer NOT NULL DEFAULT 0,
  failed_sources integer NOT NULL DEFAULT 0,
  PRIMARY KEY (tenant_id, id)
);
CREATE INDEX devices_hostname ON devices (tenant_id, lower(hostname));
CREATE INDEX devices_last_report ON devices (tenant_id, last_report_at);

-- 最新のレポートの JSON（端末ごとに 1 件）
CREATE TABLE device_reports (
  tenant_id uuid NOT NULL,
  device_id uuid NOT NULL,
  report_id uuid NOT NULL,
  schema_version integer NOT NULL,
  received_at timestamptz NOT NULL DEFAULT now(),
  host jsonb NOT NULL,
  PRIMARY KEY (tenant_id, device_id),
  FOREIGN KEY (tenant_id, device_id) REFERENCES devices (tenant_id, id) ON DELETE CASCADE
);

-- 端末ごとの今の状態（端末 × パッケージ 1 行）
CREATE TABLE device_packages (
  tenant_id uuid NOT NULL,
  device_id uuid NOT NULL,
  source_id text NOT NULL,
  name text NOT NULL,
  installed text NOT NULL,
  latest text,
  status text NOT NULL,
  vuln_count integer NOT NULL DEFAULT 0,
  max_severity text,
  FOREIGN KEY (tenant_id, device_id) REFERENCES devices (tenant_id, id) ON DELETE CASCADE
);
CREATE INDEX device_packages_device ON device_packages (tenant_id, device_id);
CREATE INDEX device_packages_name ON device_packages (tenant_id, lower(name));
CREATE INDEX device_packages_status ON device_packages (tenant_id, status);

-- 端末 × 脆弱性。CVE / OSV の ID で探すのに使う
CREATE TABLE device_vulns (
  tenant_id uuid NOT NULL,
  device_id uuid NOT NULL,
  source_id text NOT NULL,
  package_name text NOT NULL,
  vuln_id text NOT NULL,
  aliases text[] NOT NULL DEFAULT '{}',
  severity text NOT NULL,
  FOREIGN KEY (tenant_id, device_id) REFERENCES devices (tenant_id, id) ON DELETE CASCADE
);
CREATE INDEX device_vulns_device ON device_vulns (tenant_id, device_id);
CREATE INDEX device_vulns_id ON device_vulns (tenant_id, upper(vuln_id));
CREATE INDEX device_vulns_aliases ON device_vulns USING gin (aliases);

-- 操作の記録（誰がトークンを発行・取り消したか など）
CREATE TABLE audit_log (
  tenant_id uuid NOT NULL REFERENCES tenants (id) ON DELETE CASCADE,
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  at timestamptz NOT NULL DEFAULT now(),
  actor text NOT NULL,
  action text NOT NULL,
  target text NOT NULL DEFAULT '',
  detail jsonb NOT NULL DEFAULT '{}'
);
CREATE INDEX audit_log_at ON audit_log (tenant_id, at DESC);

DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['users', 'sessions', 'enroll_tokens', 'devices', 'device_reports',
                           'device_packages', 'device_vulns', 'audit_log'] LOOP
    EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format(
      'CREATE POLICY tenant_isolation ON %I '
      'USING (tenant_id = NULLIF(current_setting(''app.tenant_id'', true), '''')::uuid) '
      'WITH CHECK (tenant_id = NULLIF(current_setting(''app.tenant_id'', true), '''')::uuid)', t);
  END LOOP;
END
$$;

# Version Checker（PC 版）

PC に入っているソフトウェアとライブラリの版を調べ、最新版と比べます。macOS・Linux・Windows で動きます。
同じ本体を **GUI・CLI・サーバー** の 3 つの形で使えます。

```
packages/version_checker_protocol      送受信の JSON の型と文言表（英語・日本語）
packages/version_checker_core          版を調べる本体（純粋な Dart。結果は JSON にできる）
packages/version_checker_cli           CLI と HTTP サーバー（1 つの実行ファイル）。admin への送信（agent）も
lib/                                   GUI（Flutter デスクトップ）。この PC かサーバーの結果を表示
packages/version_checker_admin_server  admin のサーバー（多数の端末から集める。PostgreSQL）
apps/admin_web                         admin の管理画面（Flutter Web。英語・日本語）
```

GUI と CLI は `VersionBackend` という窓口だけを使います。実装は 2 つあり、この PC を調べる `VersionChecker` と、サーバーに聞く `VersionCheckerClient` です。そのため GUI でも CLI でも、ほかのホスト（サーバー）の結果を同じように見られます。

## 調べるもの

調べるのはホストに入っているものです（プロジェクトの依存は調べません）。

| ID | ソース | OS | 入っている版 | 最新版 |
| --- | --- | --- | --- | --- |
| `runtimes` | 開発ツール本体（Git・Node.js・Python・Go・Rust・Ruby・PHP・.NET・Docker・kubectl・PostgreSQL） | すべて | `<コマンド> --version` | [endoflife.date](https://endoflife.date/)（同じ系列の最新版・サポート期限） |
| `homebrew` | Homebrew（formula・cask） | macOS・Linux | `brew list --versions` | `brew outdated --json=v2` |
| `apt` | apt | Linux | `dpkg-query` | `apt list --upgradable`（前回の `apt update` の情報） |
| `dnf` | dnf | Linux | `rpm -qa` | `dnf check-update` |
| `pacman` | pacman | Linux | `pacman -Q` | `pacman -Qu`（前回の同期の情報） |
| `flatpak` | Flatpak（アプリ・ランタイム） | Linux | `flatpak list` | `flatpak remote-ls --updates` |
| `snap` | Snap | Linux | `snap list` | `snap refresh --list` |
| `winget` | winget | Windows | `winget list` | `winget list` の「利用可能」列 |
| `scoop` | Scoop | Windows | `scoop list` | `scoop status` |
| `choco` | Chocolatey | Windows | `choco list` | `choco outdated` |
| `npm` | npm（グローバル） | すべて | `npm ls -g` | `npm outdated -g` |
| `pip` | pip | すべて | `pip list` | `pip list --outdated` |
| `gem` | RubyGems | すべて | `gem list` | `gem outdated` |
| `cargo` | cargo install で入れたコマンド | すべて | `cargo install --list` | crates.io の索引（`index.crates.io`） |

入っていないパッケージマネージャーは自動で外れます。状態は `ok`（最新）・`outdated`（更新あり）・`eol`（サポート終了）・`unknown`（不明）の 4 つです。アプリは調べるだけで、更新はしません（更新コマンドを出すだけです）。

## 脆弱性

[OSV.dev](https://osv.dev/)（無料・キー不要の脆弱性データベース）などと照らし合わせて、脆弱性のあるパッケージに印を付けます。状態（最新・更新ありなど）とは別の印なので、「最新だが脆弱性あり」も出ます。**最初は切ってあります。**

| 対象 | 情報源 |
| --- | --- |
| npm・pip・RubyGems・cargo | OSV（GitHub Advisory・PyPA・RustSec など） |
| apt（Debian・Ubuntu） | OSV（Debian Security Tracker・Ubuntu CVE Tracker）。**HIGH 以上だけを出す** |
| Go 本体 | OSV の `Go/stdlib` |
| Node.js 本体 | 公式のリリース一覧（`nodejs.org/dist/index.json`）のセキュリティリリースの印 |
| Homebrew・winget・Scoop・Chocolatey・Flatpak・Snap・dnf・pacman | まだ対象外 |

調べ方は 2 つあります。

| 調べ方 | 何を送るか | 向いている場面 |
| --- | --- | --- |
| `api` | パッケージ名と版を OSV.dev に送る | GUI・CLI（手軽） |
| `offline` | 何も送らない。OSV のデータ（ecosystem ごとの zip）を落として、この PC の中で照らし合わせる | サーバー |

`offline` は入っているものの分だけ落とします（目安: Ubuntu 約 1 GB、npm 約 230 MB、Debian 約 95 MB、PyPI 約 40 MB）。1 日 1 回、変わっていれば取り直します。置き場所は `--vulns-dir` で変えられます（既定は OS のキャッシュの場所）。

重大度は、Ubuntu 自身の重大度 → GitHub Advisory の重大度 → CVSS v3 から計算した点数、の順に決めます。わからないものは「不明」です（Debian・Ubuntu では HIGH 以上に入らないので出ません）。

## CLI

```sh
# ビルド（その OS 用の実行ファイルが 1 つできる。Dart は不要になる）
fvm dart compile exe packages/version_checker_cli/bin/version_checker.dart -o version_checker

version_checker sources                         # 調べられるソースの一覧
version_checker check                           # 表で出す
version_checker check --filter attention        # 更新あり・サポート終了だけ
version_checker check -s apt -s snap -f json    # ソースを選んで JSON
version_checker check -f csv > report.csv
version_checker check --exit-code               # 要対応（脆弱性を含む）があれば終了コード 1（CI・監視向け）
version_checker check --vulns api --filter vuln # 脆弱性のあるものだけ（OSV.dev に問い合わせる）
version_checker check --vulns offline --vulns-dir /data/osv   # データを落として調べる
version_checker check --server http://host:8080 --token XXX   # サーバーの結果を見る
```

終了コード: 0 成功 / 1 `--exit-code` で要対応あり / 2 使い方の誤り / 3 サーバーにつながらない

## サーバー

```sh
version_checker serve                                      # 127.0.0.1:8080、6 時間ごとに調べ直す
version_checker serve --host 0.0.0.0 --token XXX --interval 1h
version_checker serve --vulns offline --vulns-dir /var/cache/version-checker   # 脆弱性も（何も送らない）
```

ほかの PC から見られるようにする（`--host 0.0.0.0`）ときは、入っているソフトの一覧が見えてしまうので必ず `--token` を付けてください（環境変数 `VERSION_CHECKER_TOKEN` でも指定できます）。

| メソッド | パス | 中身 |
| --- | --- | --- |
| GET | `/healthz` | 動いているか（トークン不要） |
| GET | `/api/v1/host` | ホスト名・OS |
| GET | `/api/v1/sources` | ソースの一覧 |
| GET | `/api/v1/report` | 全ソースの結果（ためてある結果） |
| POST | `/api/v1/refresh` | 全ソースを調べ直して返す |
| GET | `/api/v1/sources/<id>` | 1 ソースの結果（ためてある結果） |
| POST | `/api/v1/sources/<id>/refresh` | 1 ソースを調べ直して返す |
| GET | `/metrics` | Prometheus 形式（`version_checker_is_latest_version` など） |

`/metrics` は jetstack/version-checker と同じ名前の `version_checker_is_latest_version`（最新なら 1）を出すので、同じ Grafana のダッシュボードやアラートの考え方を使えます。ほかに `version_checker_vulnerabilities`（重大度ごとの脆弱性の数）・`version_checker_end_of_life`・`version_checker_source_up`・`version_checker_last_check_timestamp_seconds` があります。

### Docker

```sh
docker compose up --build                                   # http://127.0.0.1:8080 で serve を立てる
VERSION_CHECKER_PORT=18080 docker compose up --build        # ポートを変える
VERSION_CHECKER_TOKEN=XXX docker compose up --build         # トークンを付ける
docker compose run --rm server check --filter attention     # 1 回だけ調べる（引数は CLI と同じ）
```

- **調べるのはコンテナの中身です**（Debian のイメージに入っている apt のパッケージなど）。この PC やコンテナを動かしているホストに入っているものは見えません。ホストを調べるときは、ホストで `version_checker serve` を動かしてください
- ポートはこの PC の中（`127.0.0.1` と `::1`）にだけ開きます。ほかの PC に開くときは `compose.yaml` の `127.0.0.1:` を外して `::1` の行を消し、必ずトークンを付けてください
- ログに出る `http://0.0.0.0:8080 で待ち受けています` は**コンテナの中**のアドレスです。この PC から開くのは `http://localhost:<VERSION_CHECKER_PORT>`（既定は 8080）です
- 脆弱性を offline で調べるときは、`compose.yaml` のコメントにある `command` に切り替えます。データはボリューム（`/data`）に置くので、作り直しても落とし直しません
- イメージは Dart だけでビルドします（GUI を外した workspace を作り、`pubspec.lock` の版をそのまま使います）。Dart の版は `Dockerfile` の `DART_VERSION` で、`.fvmrc` の Flutter に入っている Dart と合わせます

## admin（多数の端末をまとめて見る）

社内の PC・サーバー（client）が調べた結果を admin に送り、管理者が Web の管理画面でまとめて見ます。client は admin が無くても今までどおり単独で使えます（送るのは設定したときだけ）。要件は [docs/admin-requirements.md](docs/admin-requirements.md) にあります。

管理画面でできること:

- **ダッシュボード**: 端末の数、24 時間以内に報告した数、報告が止まった数、更新あり・サポート終了・脆弱性のある端末の数、古い版が多いパッケージ、OS と agent の版の内訳
- **端末の一覧**: ホスト名・OS・最後の報告・agent の版・件数。絞り込み・並べ替え・ページ送り
- **端末の詳細**: GUI と同じ、ソースごとの表（更新コマンドのコピー、脆弱性の一覧）
- **パッケージ検索**: 名前・版の範囲（`<20`・`>=1.2.3`）・状態・CVE / OSV の ID で探し、当てはまる端末を出す
- **設定**: 登録トークンの発行と取り消し、管理者（owner / admin / viewer）、報告が止まったとみなす時間、レポートを残す日数、操作の記録

### admin を立てる（Docker）

```sh
cp deploy/admin/.env.example deploy/admin/.env      # パスワードなどを書く
docker compose -f deploy/admin/compose.yaml up --build -d
# → http://localhost:8088 を開き、.env の ADMIN_OWNER_EMAIL / ADMIN_OWNER_PASSWORD でログイン
```

- PostgreSQL・admin のサーバー・管理画面が立ちます。データはボリュームに残ります
- ポートはこの PC の中にだけ開きます。ほかの PC から使うときは、`.env` に `ADMIN_DOMAIN` と `ADMIN_TRUST_PROXY=true` を書き、`--profile https` を付けて Caddy（HTTPS。証明書は Let's Encrypt で自動）を通します。client は HTTP の URL には送りません
- 試しに client を 3 台（Node.js 18・Python 3.9・Debian のコンテナ）つなぐデモ:

  ```sh
  docker compose -f deploy/admin/compose.yaml -f deploy/admin/compose.demo.yaml up --build -d
  ```

  1 分ごとに送るので、管理画面の数字が動きます。`DEMO_VULNS=api` を付けると脆弱性も調べます（コンテナのパッケージの名前と版を OSV.dev に送ります）

### client をつなぐ

管理画面の「設定」で登録トークンを発行し、各 PC で次を実行します（コマンドは発行したときに画面に出ます）。

```sh
version_checker enroll --to https://admin.example.com --enroll-token <登録トークン>
version_checker report --dry-run      # 送る中身をそのまま見る（送らない）
version_checker report                # 調べて送る
version_checker agent install         # 6 時間ごとに送る（macOS は launchd、Linux は systemd の user timer、Windows はタスク スケジューラ。管理者の権限は要らない）
version_checker agent uninstall       # やめる
```

- 送るのは、入っているソフトウェアの名前と版、ホスト名、OS だけです
- 端末トークンは設定ファイル（macOS は `~/Library/Application Support/version_checker/agent.json`、Linux は `~/.config/version_checker/agent.json`、Windows は `%APPDATA%\version_checker\agent.json`）に、本人だけが読める権限で保存します
- 送れなかったときは保存しておき、次の回に送り直します。admin が `429` / `503` を返したら `Retry-After` まで送りません
- 社内の認証局の証明書を使う admin には `--ca-cert <PEM>` を付けます


## GUI

```sh
tool/run.sh                                       # この OS で起動（この PC を調べる）
tool/run.sh --server http://host:8080 --token XXX # 起動時にサーバーにつなぐ
tool/run.sh cli check                             # CLI を Dart のまま動かす
```

左上の接続先を押すと、「この PC」と「サーバー」を切り替えられます。その下の「脆弱性も調べる」を入れると、OSV.dev に問い合わせます（入れるときに確かめます）。サーバーにつないでいるときは、サーバーの `--vulns` の設定で決まります。

Flutter のバージョンは `.fvmrc` で固定しています（[fvm](https://fvm.app/) を使います）。

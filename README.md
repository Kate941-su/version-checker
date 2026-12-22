# Version Checker（PC 版）

PC に入っているソフトウェアとライブラリの版を調べ、最新版と比べます。macOS・Linux・Windows で動きます。
同じ本体を **GUI・CLI・サーバー** の 3 つの形で使えます。

```
packages/version_checker_core   版を調べる本体（純粋な Dart。結果は JSON にできる）
packages/version_checker_cli    CLI と HTTP サーバー（1 つの実行ファイル）
lib/                            GUI（Flutter デスクトップ）。この PC かサーバーの結果を表示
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

## CLI

```sh
# ビルド（その OS 用の実行ファイルが 1 つできる。Dart は不要になる）
fvm dart compile exe packages/version_checker_cli/bin/version_checker.dart -o version_checker

version_checker sources                         # 調べられるソースの一覧
version_checker check                           # 表で出す
version_checker check --filter attention        # 更新あり・サポート終了だけ
version_checker check -s apt -s snap -f json    # ソースを選んで JSON
version_checker check -f csv > report.csv
version_checker check --exit-code               # 要対応があれば終了コード 1（CI・監視向け）
version_checker check --server http://host:8080 --token XXX   # サーバーの結果を見る
```

終了コード: 0 成功 / 1 `--exit-code` で要対応あり / 2 使い方の誤り / 3 サーバーにつながらない

## サーバー

```sh
version_checker serve                                      # 127.0.0.1:8080、6 時間ごとに調べ直す
version_checker serve --host 0.0.0.0 --token XXX --interval 1h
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

`/metrics` は jetstack/version-checker と同じ名前の `version_checker_is_latest_version`（最新なら 1）を出すので、同じ Grafana のダッシュボードやアラートの考え方を使えます。ほかに `version_checker_end_of_life`・`version_checker_source_up`・`version_checker_last_check_timestamp_seconds` があります。

## GUI

```sh
tool/run.sh                                       # この OS で起動（この PC を調べる）
tool/run.sh --server http://host:8080 --token XXX # 起動時にサーバーにつなぐ
tool/run.sh cli check                             # CLI を Dart のまま動かす
```

左上の接続先を押すと、「この PC」と「サーバー」を切り替えられます。

Flutter のバージョンは `.fvmrc` で固定しています（[fvm](https://fvm.app/) を使います）。

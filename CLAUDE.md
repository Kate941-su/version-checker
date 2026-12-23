# version-checker-gui

PC（macOS / Linux / Windows）に入っているソフトウェア・ライブラリの版を調べ、最新版と比べて表で見せるデスクトップアプリ。
[jetstack/version-checker](https://github.com/jetstack/version-checker)（Kubernetes のコンテナの版を調べる）の PC 版という位置づけ。対象は開発者・PC やサーバーの管理者。
本体（Dart）を GUI（Flutter デスクトップ、1 つのコードで 3 OS）・CLI・HTTP サーバーの 3 つの形で使う。

## コマンド

- `fvm flutter pub get`（ルートで。pub workspace なので 6 パッケージまとめて解決し、`pubspec.lock` はルートの 1 つだけ）
- `fvm flutter analyze`（ルートで全パッケージ）
- テスト: `fvm flutter test`（GUI）、`cd apps/admin_web && fvm flutter test`（管理画面）、`cd packages/<名前> && fvm dart test`（protocol・core・cli・admin_server）
  - admin_server の DB のテストは本物の PostgreSQL に対して行う。手順は `packages/version_checker_admin_server/test/server_test.dart` の先頭（`VC_TEST_DATABASE_URL` が無いと省く）
- `tool/run.sh` — GUI をこの OS でデバッグ起動（`--server URL [--token T]` でサーバーにつなぐ、`cli <引数>` で CLI、`--list` デバイス一覧）
- `docker compose up --build` — サーバー（`serve`）をコンテナで立てる（127.0.0.1:8080。`VERSION_CHECKER_PORT`・`VERSION_CHECKER_TOKEN`）。調べるのはコンテナの中身。`Dockerfile` の `DART_VERSION` は Flutter を上げたら `fvm dart --version` に合わせる
- CLI の実行ファイル: `fvm dart compile exe packages/version_checker_cli/bin/version_checker.dart -o version_checker`
- GUI のビルド: `fvm flutter build macos|linux|windows`（各 OS の上でしかビルドできない）
- admin: `docker compose -f deploy/admin/compose.yaml up --build -d`（先に `deploy/admin/.env.example` を `.env` にコピー）。`-f deploy/admin/compose.demo.yaml` を足すと client のコンテナが 3 台つながる。管理画面だけをビルドするなら `cd apps/admin_web && fvm flutter build web --no-web-resources-cdn`

## 構成

- `packages/version_checker_protocol/` — 送受信の JSON の型（`HostReport`・`PackageInfo`・`Message`・`ReportEnvelope`・`ApiError` など）と文言表。**Flutter にも core にも依存させない**（admin はこれにだけ依存する）。ライセンスは Apache-2.0
  - **API の形そのもの**。項目を変えるときは [doc/schema-v1.md](packages/version_checker_protocol/doc/schema-v1.md)・`test/fixtures/`・テストも直す。足すだけなら `schemaVersion` は上げない
  - JSON に表示用の文を入れない。文は `Messages.xxx()` で作り（code・params・英語の予備の文）、表示する側が `MessageCatalog.ja` / `.en` で訳す。新しい code は `catalog.dart` の en・ja と `Messages` に足す（`catalog_test.dart` が抜けを見つける）
  - 読み込みは `JsonReader` で。形が違えば `ProtocolFormatException`（どの項目かの道筋つき）。知らない項目は無視する
- `packages/version_checker_core/` — 本体。**Flutter に依存させない**（CLI・サーバーを Dart だけで動かすため）
  - `lib/src/backend.dart` — `VersionBackend`（GUI・CLI が頼る唯一の窓口）。実装は `checker.dart`（この PC）と `remote.dart`（サーバーの API）
  - `lib/src/sources/` — 調べる先 1 つ = `VersionSource` 1 つ。`all_sources.dart` の一覧に足すと GUI・CLI・サーバーすべてに出る
    - 名前と説明は protocol の文言表の `source.<id>.label` / `.description`（en・ja）に書く（`checker_test.dart` が抜けを見つける）
    - 補足は `notes`（`Message` の一覧）。訳さない自由な文（リモート名など）は `Message.raw`。コマンドの失敗は `CommandException`（`CodedException`）
    - コマンドの出力を読む部分は `parseXxx()` という純粋な関数にし、`test/parsers_test.dart` に実際の出力の例でテストを書く
    - 最新版は「パッケージマネージャーの outdated / upgradable の結果」を使う。自分で探すのは開発ツール本体（endoflife.date）と cargo（crates.io の索引）だけ
    - ネットワークを使うソースは `FetchText` を受け取り、テストで差し替える
  - `lib/src/vulns/` — 脆弱性。ソースは行に `osv`（OSV での種類・名前・版）を付けるだけで、`VulnScanner` が後でまとめて引いて `vulns` を付ける
  - 情報源: `OsvApiProvider`（API）、`OsvOfflineProvider`（OSV の zip を落として索引を作る。`zip_reader.dart` で 1 件ずつ読む）、`NodeReleaseProvider`
  - 照合と重大度は `osv_match.dart` の純粋な関数（Debian の版は dpkg と同じ規則、npm・crates・Go は semver）。API と offline で結果が同じになることを実データで確かめてある
  - apt は OSV がソースパッケージ名で載っているので、dpkg からソースパッケージ名と版も取る。ecosystem は `/etc/os-release` から（派生ディストリビューションは対象外）
- `lib/src/runner.dart` — 外部コマンドの実行。GUI 起動では PATH が短いので、ログインシェルの PATH を読み込む。Windows は `runInShell`（.cmd を動かすため）
- `packages/version_checker_cli/` — `check`・`sources`・`serve`。サーバーは結果をためて `--interval` ごとに調べ直す。`/metrics` の名前は jetstack/version-checker に合わせている
- `packages/version_checker_cli/lib/src/agent.dart` — admin への送信（`enroll`・`report`・`agent install`）。設定は `agent.json`（本人だけが読める権限）、送れなかったものは `agent-state.json`
- `packages/version_checker_admin_server/` — admin のサーバー（shelf・postgres。AGPL-3.0）。**core に依存させない**（protocol だけ）
  - `migrations/NNNN_*.sql` — 番号つきの SQL。起動時に順に当てる。**一度リリースしたファイルは書き換えない**（直すときは新しい番号を足す）
  - すべての表に `tenant_id` と RLS。テナントの行は必ず `Db.tenant()` の中で読み書きする。サーバーはスーパーユーザー・BYPASSRLS の役割では起動しない（`docker/postgres-init.sh` が普通の役割を作る）
  - トークン（登録・端末・ログイン）は `vce_`/`vcd_`/`vcs_` ＋テナント ID ＋乱数。DB にはハッシュだけを置く
  - `lib/admin_api.dart` — 管理画面と共有する API の型。`dart:io` を import しない（Flutter Web から読むため）
- `apps/admin_web/` — 管理画面（Flutter Web。AGPL-3.0）。文言は `lib/l10n/app_{en,ja}.arb`（gen-l10n）、送受信の `Message` は protocol の文言表で訳す。フォント（Noto Sans JP）は同梱する（外の CDN から読まない）
- `deploy/admin/` — 自分で立てる版の Docker（PostgreSQL・admin・Caddy）とデモの client
- `lib/` — GUI。`app_state.dart`（ChangeNotifier。`VersionBackend` だけを使い、この PC かサーバーかを知らない）、`ui/`

## 決まっていること

- ソースは公開する。ライセンスは client（core・CLI・GUI・protocol）が Apache-2.0、admin（サーバー・Web）が AGPL-3.0。admin の要件は [docs/admin-requirements.md](docs/admin-requirements.md)
- 調べるのは**ホストに入っているもの**だけ。プロジェクトの依存（lockfile）は調べない
- 脆弱性は状態とは別の印。**最初は切ってある**（パッケージの一覧を外に送ることになるため）。GUI・CLI は API（GUI は入れるときに確かめる）、サーバーは offline をすすめる
- Debian・Ubuntu の脆弱性は **HIGH 以上だけ**を出す（`minimumSeverity`）。数が多すぎるため
- 調べるだけで、更新はしない（更新コマンドを出すだけ）。管理者権限を求めない
- 外への通信は各パッケージマネージャー自身と endoflife.date・index.crates.io・nodejs.org、脆弱性を入れたときの OSV（api.osv.dev / osv-vulnerabilities.storage.googleapis.com）、**利用者が設定した admin**（`enroll` したときだけ）だけ。解析 SDK は入れない。admin の管理画面も外から何も読み込まない（CSP で自分のサーバーだけに絞っている）
- client は HTTP の admin には送らない（localhost と `--allow-http` を除く）
- サーバーの既定は 127.0.0.1。外に開くときはトークンを付ける（入っているソフトの一覧は攻撃の手がかりになるため）
- macOS の GUI はサンドボックスを外している（外部コマンドを動かすため）。そのため Mac App Store には出せない
- 文言は英語と日本語の 2 つにする（admin の MVP と同時。今のコードはまだ日本語だけ）。CLI の状態名は grep しやすい英語（ok / outdated / eol / unknown）。送受信の JSON には表示用の文を入れず、ID とエラーコードを入れて表示する側で訳す

## まだ決まっていないこと

- 配布方法（GitHub Releases、Homebrew cask、winget など）とコード署名・公証
- 英語と日本語以外の言語、結果の保存・定期チェック・通知
- 脆弱性の対象を広げる: dnf（`dnf updateinfo list --security`）、pacman（Arch の security tracker）、Homebrew・winget など（信頼できる対応表が無い）
- offline のデータの差分更新（今は変わっていれば zip を丸ごと取り直す。OSV の `modified_id.csv` で差分にできる）
- 追加するソース候補: Microsoft Store、macOS の /Applications と softwareupdate、rustup のツールチェーン
- サーバーの HTTPS（今は HTTP のみ。外に出すなら前にリバースプロキシを置く）
- admin の MVP の残り（要件は [docs/admin-requirements.md](docs/admin-requirements.md)）: GUI・CLI の英語と日本語の切り替え、利用者に知らせる文面のひな形、`pg_dump` のバックアップの手順とスクリプト、ダッシュボードの数字の事前集計（今は問い合わせのたびに数える）、版の範囲の検索を SQL でする（今は名前などで絞った先頭 2 万件を Dart で比べる）
- admin の受け取りの列はサーバーのメモリの中（再起動すると保存前のレポートは消える。次の回の送信で埋まる）。台数が増えたら外の列にするか
- SaaS の段階のもの: 複数テナントのログイン（今は最初のテナントにログインする）・OIDC・課金・テナントの申し込み

# version-checker-gui

PC（macOS / Linux / Windows）に入っているソフトウェア・ライブラリの版を調べ、最新版と比べて表で見せるデスクトップアプリ。
[jetstack/version-checker](https://github.com/jetstack/version-checker)（Kubernetes のコンテナの版を調べる）の PC 版という位置づけ。対象は開発者・PC やサーバーの管理者。
本体（Dart）を GUI（Flutter デスクトップ、1 つのコードで 3 OS）・CLI・HTTP サーバーの 3 つの形で使う。

## コマンド

- `fvm flutter pub get`（ルートで。pub workspace なので 3 パッケージまとめて解決し、`pubspec.lock` はルートの 1 つだけ）
- `fvm flutter analyze`（ルートで全パッケージ）
- テスト: `fvm flutter test`（GUI）、`cd packages/version_checker_core && fvm dart test`、`cd packages/version_checker_cli && fvm dart test`
- `tool/run.sh` — GUI をこの OS でデバッグ起動（`--server URL [--token T]` でサーバーにつなぐ、`cli <引数>` で CLI、`--list` デバイス一覧）
- CLI の実行ファイル: `fvm dart compile exe packages/version_checker_cli/bin/version_checker.dart -o version_checker`
- GUI のビルド: `fvm flutter build macos|linux|windows`（各 OS の上でしかビルドできない）

## 構成

- `packages/version_checker_core/` — 本体。**Flutter に依存させない**（CLI・サーバーを Dart だけで動かすため）
  - `lib/src/backend.dart` — `VersionBackend`（GUI・CLI が頼る唯一の窓口）。実装は `checker.dart`（この PC）と `remote.dart`（サーバーの API）
  - `lib/src/model.dart` — 結果の型と JSON。**サーバーの API の形そのもの**なので、項目を変えるときは `fromJson` と両方のテストも直す
  - `lib/src/sources/` — 調べる先 1 つ = `VersionSource` 1 つ。`all_sources.dart` の一覧に足すと GUI・CLI・サーバーすべてに出る
    - コマンドの出力を読む部分は `parseXxx()` という純粋な関数にし、`test/parsers_test.dart` に実際の出力の例でテストを書く
    - 最新版は「パッケージマネージャーの outdated / upgradable の結果」を使う。自分で探すのは開発ツール本体（endoflife.date）と cargo（crates.io の索引）だけ
    - ネットワークを使うソースは `FetchText` を受け取り、テストで差し替える
  - `lib/src/runner.dart` — 外部コマンドの実行。GUI 起動では PATH が短いので、ログインシェルの PATH を読み込む。Windows は `runInShell`（.cmd を動かすため）
- `packages/version_checker_cli/` — `check`・`sources`・`serve`。サーバーは結果をためて `--interval` ごとに調べ直す。`/metrics` の名前は jetstack/version-checker に合わせている
- `lib/` — GUI。`app_state.dart`（ChangeNotifier。`VersionBackend` だけを使い、この PC かサーバーかを知らない）、`ui/`

## 決まっていること

- 調べるのは**ホストに入っているもの**だけ。プロジェクトの依存（lockfile）は調べない
- 調べるだけで、更新はしない（更新コマンドを出すだけ）。管理者権限を求めない
- 外への通信は各パッケージマネージャー自身と endoflife.date・index.crates.io だけ。解析 SDK は入れない
- サーバーの既定は 127.0.0.1。外に開くときはトークンを付ける（入っているソフトの一覧は攻撃の手がかりになるため）
- macOS の GUI はサンドボックスを外している（外部コマンドを動かすため）。そのため Mac App Store には出せない
- GUI の文言は日本語。CLI の状態名は grep しやすい英語（ok / outdated / eol / unknown）

## まだ決まっていないこと

- 配布方法（GitHub Releases、Homebrew cask、winget など）とコード署名・公証
- 多言語化、結果の保存・定期チェック・通知
- 追加するソース候補: Microsoft Store、macOS の /Applications と softwareupdate、rustup のツールチェーン
- サーバーの HTTPS（今は HTTP のみ。外に出すなら前にリバースプロキシを置く）
- 複数のサーバーをまとめて見る画面

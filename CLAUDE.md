# version-checker-gui

PC（macOS / Linux / Windows）に入っているソフトウェア・ライブラリの版を調べ、最新版と比べて表で見せるデスクトップアプリ。
[jetstack/version-checker](https://github.com/jetstack/version-checker)（Kubernetes のコンテナの版を調べる）の PC 版という位置づけ。対象は開発者・PC の管理者。Flutter デスクトップ（1 つのコードで 3 OS）。

## コマンド

- `fvm flutter pub get` / `fvm flutter analyze` / `fvm flutter test`
- `tool/run.sh` — この OS でデバッグ起動（`--list` デバイス一覧、`--probe` 画面なしで各ソースの結果を表示、その他の引数は `flutter run` へ）
- `fvm dart run tool/probe.dart [ソースID…]` — 実機のコマンド出力が読めるかを確かめる（各 OS での不具合調べに使う）
- ビルド: `fvm flutter build macos|linux|windows`（各 OS の上でしかビルドできない）

## 構成

- `lib/src/sources/` — 調べる先 1 つ = `VersionSource` 1 つ。`all_sources.dart` の一覧に足すと画面に出る
  - コマンドの出力を読む部分は `parseXxx()` という純粋な関数にし、`test/parsers_test.dart` に実際の出力の例でテストを書く
  - 最新版は「パッケージマネージャーの outdated / upgradable の結果」を使う（自分で版を比べるのは開発ツール本体だけ）
- `lib/src/runner.dart` — 外部コマンドの実行。GUI 起動では PATH が短いので、ログインシェルの PATH を読み込む。Windows は `runInShell`（.cmd を動かすため）
- `lib/src/sources/runtimes.dart` — Git・Node.js などの本体。最新版とサポート期限は endoflife.date の API
- `lib/src/app_state.dart` — 画面の状態（ChangeNotifier。状態管理パッケージは使っていない）
- `lib/src/ui/home_page.dart` — 画面

## 決まっていること

- 調べるだけで、更新はしない（更新コマンドをコピーできるだけ）。管理者権限を求めない
- 外への通信は各パッケージマネージャー自身と endoflife.date だけ。解析 SDK は入れない
- macOS はサンドボックスを外している（外部コマンドを動かすため）。そのため Mac App Store には出せない
- UI の文言は日本語

## まだ決まっていないこと

- 配布方法（GitHub Releases、Homebrew cask、winget など）とコード署名・公証
- 多言語化、結果の保存・定期チェック・通知
- 追加するソース候補: cargo、Flatpak / Snap、Microsoft Store、macOS の /Applications、プロジェクトの lockfile（package-lock.json・pubspec.lock など）

# Version Checker（デスクトップ版）

PC に入っているソフトウェアとライブラリの版を調べ、最新版と比べるアプリです。macOS・Linux・Windows で動きます。

## 調べるもの

| ソース | OS | 入っている版 | 最新版 |
| --- | --- | --- | --- |
| 開発ツール本体（Git・Node.js・Python・Go・Rust・Ruby・PHP・.NET・Docker・kubectl・PostgreSQL） | すべて | `<コマンド> --version` | [endoflife.date](https://endoflife.date/)（同じ系列の最新版・サポート期限） |
| Homebrew（formula・cask） | macOS・Linux | `brew list --versions` | `brew outdated --json=v2` |
| apt | Linux | `dpkg-query` | `apt list --upgradable`（前回の `apt update` の情報） |
| dnf | Linux | `rpm -qa` | `dnf check-update` |
| pacman | Linux | `pacman -Q` | `pacman -Qu`（前回の同期の情報） |
| winget | Windows | `winget list` | `winget list` の「利用可能」列 |
| Scoop | Windows | `scoop list` | `scoop status` |
| Chocolatey | Windows | `choco list` | `choco outdated` |
| npm（グローバル） | すべて | `npm ls -g` | `npm outdated -g` |
| pip | すべて | `pip list` | `pip list --outdated` |
| RubyGems | すべて | `gem list` | `gem outdated` |

入っていないパッケージマネージャーは自動で外します。状態は「最新」「更新あり」「サポート終了」「不明」の 4 つで、更新ありの行からは更新コマンドをコピーできます（アプリ自身は更新しません）。

## 動かす

```sh
tool/run.sh           # この OS で起動
tool/run.sh --probe   # 画面を出さずに結果をターミナルに出す
```

Flutter のバージョンは `.fvmrc` で固定しています（[fvm](https://fvm.app/) を使います）。

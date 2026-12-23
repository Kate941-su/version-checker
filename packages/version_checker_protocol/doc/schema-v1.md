# 送受信の JSON の形（schemaVersion 1）

version_checker の client（GUI・CLI・agent）と、admin・`version_checker serve` の API がやりとりする JSON の形。Dart の型は `package:version_checker_protocol` にあり、この文書はその説明。

例は [test/fixtures/report_v1.json](../test/fixtures/report_v1.json)（1 台分のレポート）と [test/fixtures/envelope_v1.json](../test/fixtures/envelope_v1.json)（admin に送る 1 回分）。admin 側のテストもこのファイルを使う。

## 決まり

- **知らない項目は無視する。** 項目を足すだけなら `schemaVersion` は上げない
- **意味が変わる変更**（項目の名前や型を変える、消す）のときだけ `schemaVersion` を上げる。admin は今の版と 1 つ前の版を受け付ける（`isSupportedSchema`）
- 時刻は UTC の ISO 8601（`2026-12-22T09:00:00.000Z`）
- 値が無い項目は、たいてい書かない（`latest` だけは `null` を書く）
- 必須の項目が無い・型が違うときは、読む側が `ProtocolFormatException`（どの項目かの道筋つき。例: `$.sources[1].packages[0].installed`）を投げる。admin はこれを 400 で返す

## 表示する文（Message）

JSON には表示用の文を入れず、コードと引数を入れる。表示する側が `MessageCatalog`（英語・日本語）で訳す。

```json
{ "code": "commandFailed", "params": { "command": "pip list", "exitCode": "1", "detail": "..." }, "text": "pip list failed (exit code 1)\n..." }
```

| 項目 | 中身 |
| --- | --- |
| `code` | 文の種類。一覧は `lib/src/catalog.dart` |
| `params` | 文に埋める値（すべて文字列）。訳さない（版・コマンド名・エラーの詳細など）。無ければ書かない |
| `text` | 英語の文。**知らない `code` のとき**（新しい client と古い admin の組み合わせなど）はこれをそのまま出す |

`code` が `raw` のものは訳さない自由な文（パッケージマネージャーのリモート名など）で、`text` だけを持つ。

古い形（`error` や `note` が文字列）を読んだときは `raw` として扱う。

## HostReport（1 台分の結果）

`GET /api/v1/report` の本文、`ReportEnvelope.host` の中身。

| 項目 | 型 | 中身 |
| --- | --- | --- |
| `hostname` | string | ホスト名 |
| `os` | `macos` / `linux` / `windows` | |
| `osVersion` | string | OS の版の文字列 |
| `checkedAt` | time | 調べ始めた時刻 |
| `summary` | object | 全パッケージの件数（`total`・`upToDate`・`outdated`・`endOfLife`・`unknown`・`vulnerable`）。読む側は使わずに数え直してよい |
| `sources` | SourceReport[] | ソースごとの結果 |

## SourceReport（1 つのソースの結果）

| 項目 | 型 | 中身 |
| --- | --- | --- |
| `source` | SourceInfo | どのソースか |
| `checkedAt` | time | |
| `elapsedMs` | int | かかった時間 |
| `ok` | bool | `error` が無ければ true（書くだけ。読む側は `error` で判断する） |
| `error` | Message? | 失敗した理由。このときパッケージは空 |
| `vulnError` | Message? | 脆弱性を調べられなかった理由（版の一覧は出せている） |
| `summary` | object | このソースの件数（HostReport と同じ形） |
| `packages` | PackageInfo[] | |

## SourceInfo（調べる先）

`GET /api/v1/sources` は、これの配列。

| 項目 | 型 | 中身 |
| --- | --- | --- |
| `id` | string | `apt`・`homebrew`・`runtimes` など。表示名は `source.<id>.label` を文言表で引く |
| `label` | string | 英語の名前（文言表に無い id のときに出す） |
| `description` | string | 英語の説明（同上） |
| `available` | bool | この PC にコマンドが入っているか |

## PackageInfo（パッケージ 1 件）

| 項目 | 型 | 中身 |
| --- | --- | --- |
| `name` | string | 表示名 |
| `id` | string? | パッケージマネージャー上の ID（名前と違うときだけ） |
| `installed` | string | 入っている版 |
| `latest` | string \| null | 最新版。わからなければ null |
| `status` | `upToDate` / `outdated` / `endOfLife` / `unknown` | **client の判定**。読む側は計算し直さずにこれを使う（無いときだけ版から決める） |
| `notes` | Message[] | 補足（系列のサポート期限など） |
| `outdated` | bool? | パッケージマネージャーが「更新あり」と言ったか |
| `eol` | bool | サポート終了の系列なら true（false のときは書かない） |
| `upgradeCommand` | string? | 更新するコマンド（更新があるときだけ） |
| `osv` | object? | 脆弱性データベースで引くときの `{ecosystem, name, version}`（OSV の ecosystem。`Debian:12`・`npm`・`PyPI` など。Node.js 本体は独自の `Node.js`）。admin が後で判定し直すときに使える |
| `vulns` | Vulnerability[] | 見つかった脆弱性（重い順）。調べていなければ書かない |

## Vulnerability

| 項目 | 型 | 中身 |
| --- | --- | --- |
| `id` | string | OSV の ID（`GHSA-…`・`DEBIAN-CVE-…` など） |
| `summary` | string? | OSV の要約（英語のまま。訳さない） |
| `severity` | `critical` / `high` / `medium` / `low` / `unknown` | 知らない値は `unknown` として読む |
| `fixed` | string? | 直った版 |
| `aliases` | string[] | 別名（`CVE-…`） |
| `url` | string | 説明のページ（書くだけ。読む側は使わなくてよい） |

## ReportEnvelope（client → admin、`POST /api/v1/reports`）

| 項目 | 型 | 中身 |
| --- | --- | --- |
| `schemaVersion` | int | 今は 1 |
| `reportId` | string | UUID。送り直しても同じ。admin は 2 回目を捨てる |
| `deviceId` | string | 端末の UUID（client が初回に作って保存する） |
| `agentVersion` | string | client の版。admin が古い agent を見つけるのに使う |
| `sentAt` | time | 送った時刻 |
| `host` | HostReport | |

本文は `Content-Encoding: gzip` で送る。認証は `Authorization: Bearer <端末トークン>`。

## 端末の登録（`POST /api/v1/enroll`）

要求（EnrollRequest）:

| 項目 | 型 | 中身 |
| --- | --- | --- |
| `enrollToken` | string | admin が発行した登録トークン |
| `deviceId` | string | 端末の UUID |
| `host` | object | `{hostname, os, osVersion}`（HostInfo） |
| `agentVersion` | string | |

応答（EnrollResponse）:

| 項目 | 型 | 中身 |
| --- | --- | --- |
| `deviceId` | string | |
| `deviceToken` | string | レポートの送信に使う。admin はハッシュだけを持つ |
| `reportIntervalSeconds` | int? | admin がすすめる送信の間隔。無ければ client の既定（6 時間） |

## エラーの本文（ApiError）

`serve` と admin の API が失敗したときの本文。

```json
{ "error": { "code": "invalidToken", "text": "Invalid token" } }
```

`error` の中身は Message。古い `serve` は `{"error": "文"}` を返すので、読む側は文字列も受け付ける（`ApiError.tryParse`）。

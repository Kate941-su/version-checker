#!/usr/bin/env bash
# デスクトップアプリをデバッグ起動する。
#   tool/run.sh             この OS（macOS / Linux / Windows）で起動
#   tool/run.sh --list      使えるデバイスの一覧
#   tool/run.sh --probe     画面を出さず、各ソースの結果をターミナルに出す
#   それ以外の引数は flutter run にそのまま渡す（例: tool/run.sh --release）
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v fvm >/dev/null 2>&1; then
  echo "fvm が見つかりません。https://fvm.app/ から入れてください。" >&2
  exit 1
fi

case "$(uname -s)" in
  Darwin) device=macos ;;
  Linux) device=linux ;;
  MINGW* | MSYS* | CYGWIN*) device=windows ;;
  *) echo "この OS には対応していません: $(uname -s)" >&2; exit 1 ;;
esac

case "${1:-}" in
  --list) exec fvm flutter devices ;;
  --probe) shift; exec fvm dart run tool/probe.dart "$@" ;;
esac

if [ "$device" = linux ] && ! command -v pkg-config >/dev/null 2>&1; then
  echo "Linux でのビルドには clang・cmake・ninja・pkg-config・libgtk-3-dev が必要です。" >&2
  exit 1
fi

fvm flutter pub get
exec fvm flutter run -d "$device" "$@"

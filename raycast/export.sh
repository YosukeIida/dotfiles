#!/usr/bin/env bash
# Raycast 2系の設定を settings.json に展開する
#
# 実行方法:
#   bash raycast/export.sh                    export 画面を開き，保存されたファイルを変換する
#   bash raycast/export.sh <file.rayconfig>   保存済みのファイルを変換する
#
# .rayconfig にはクリップボード履歴，Notes，利用記録も入るので，private に保存する．
# settings.json に書く項目は extract_settings.py の許可リストで決める．

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SAVE_DIR="$HOME/workspace/github.com/YosukeIida/dotfiles-private/raycast"

source "$HOME/.config/raycast/export.env"
export RAYCAST_EXPORT_PW

FILE="${1:-}"
if [[ -z "$FILE" ]]; then
  MARKER="$(mktemp)"
  trap 'rm -f "$MARKER"' EXIT
  open "raycast://extensions/raycast/raycast/export-settings-data"
  echo "パスワードは ~/.config/raycast/export.env の RAYCAST_EXPORT_PW，保存先は $SAVE_DIR"
  echo "保存を待っています（最大180秒）..."
  for _ in $(seq 1 180); do
    FILE="$(find "$SAVE_DIR" -maxdepth 1 -name '*.rayconfig' -newer "$MARKER" | head -1)"
    [[ -n "$FILE" ]] && break
    sleep 1
  done
  [[ -n "$FILE" ]] || { echo "Error: タイムアウト（180秒）" >&2; exit 1; }
  sleep 1
fi

uv run -q --script "$SCRIPT_DIR/extract_settings.py" "$FILE" "$SCRIPT_DIR/settings.json"
echo "完了: $SCRIPT_DIR/settings.json"

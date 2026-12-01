#!/usr/bin/env bash
# Claude Code 用の node・npm・npx のガード。claude シムが PATH 先頭（fallback）に注入する。
# 基本の環境では node を使えない状態にし、plugin の中の処理と egatari だけを通す。
# PATH から node を外すだけにしないのは、plugin の hook（ponytail は `node -e`）と skill
# （claude-paper の `npm install`・`node …/parse-pdf.js`、egatari-studio の `npx egatari@…`）が
# 素の node を呼ぶため。
set -uo pipefail

prog="$(basename "$0")" # node / npm / npx
self="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/$(basename "${BASH_SOURCE[0]}")"
plugins="$HOME/.claude/plugins/"
nix_node_bin="$HOME/.local/share/claude-runtime/node/bin"

# 1. 宣言した場所（devshell など）にある本物を優先する。自分と同じ実体（symlink 経由の
#    ガード）と、ガード用の nix の node は候補から外す。
#    候補リストは fd 3 で読む（python-guard と同じ理由: exec 先の stdin を奪わない）。
while IFS= read -r candidate <&3; do
  real="$(cd "$(dirname "$candidate")" 2>/dev/null && pwd -P)/$(basename "$candidate")"
  [[ "$real" -ef "$self" ]] && continue
  [[ "$candidate" == "$nix_node_bin/"* ]] && continue
  exec "$candidate" "$@"
done 3< <(type -ap "$prog" 2>/dev/null)

# 2. plugin の中の処理と egatari だけを nix の node で通す。
allowed=
[[ -n "${CLAUDE_PLUGIN_ROOT:-}" ]] && allowed=1 # hook（Claude Code が hook にだけ渡す）
[[ "$PWD/" == "$plugins"* ]] && allowed=1       # skill が plugin の中に cd して npm を流す
for arg in "$@"; do
  [[ "$arg" == "$plugins"* ]] && allowed=1      # skill が plugin のスクリプトを node に渡す
done
if [[ "$prog" == npx ]]; then
  for arg in "$@"; do
    [[ "$arg" == -* ]] && continue
    # 最初の非オプション引数が egatari の包み、または egatari-studio の skill が書き出しの前に呼ぶ
    # `npx playwright-core install chromium` のときだけ
    [[ "$arg" == egatari@* || "$arg" == playwright-core || "$arg" == playwright-core@* ]] && allowed=1
    break
  done
fi

if [[ -n "$allowed" ]]; then
  # npx・npm が起動する子の `#!/usr/bin/env node` が解決できるよう、この処理の中でだけ node を PATH に置く。
  PATH="$nix_node_bin:$PATH" exec "$nix_node_bin/$prog" "$@"
fi

echo "ここでは $prog を使えません（node はこの環境に入れていません）。" >&2
echo "node が要る repo では devshell で宣言してください（dotfiles の devShells.node を .envrc の use flake で読めます）。" >&2
exit 127

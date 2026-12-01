#!/usr/bin/env bash
# Claude Code 用の python・python3 のガード。claude シムが PATH 先頭（fallback）に注入する。
# /usr/bin の system python（Xcode CLT）には落とさず、どこで呼ばれても uv の python で動かす。
set -uo pipefail

prog="$(basename "$0")" # "python3" または "python"
self="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$prog"

# 1. nix devShell が有効（IN_NIX_SHELL）なら、devShell が提供する本物の python に委譲する
#    （自分自身と /usr/bin/<prog> は候補から除外する）。
#    候補リストは fd 3 で読む: `done < <(...)` だと exec される python の stdin が
#    候補リストに差し替わり、`python3 - <<EOF` 形式（heredoc を渡す hook 等）が
#    「候補パスの残りを Python コードとして解釈 → SyntaxError」で全滅するため。
#    （mapfile は macOS の bash 3.2 に無いので使わない）
if [[ -n "${IN_NIX_SHELL:-}" ]]; then
  while IFS= read -r candidate <&3; do
    if [[ "$candidate" != "$self" && "$candidate" != "/usr/bin/$prog" ]]; then
      exec "$candidate" "$@"
    fi
  done 3< <(type -ap "$prog" 2>/dev/null)
fi

# 2. uv がインタプリタを探すための probe（`-I -B -c "… get_interpreter_info …"`）には応じない。
#    応じて uv を呼び返すと、1段目の uv が保持するロックを2段目が待って無音でデッドロックする
#    （.venv の無い初回 `uv sync` が固まった。2026-08-21 Mac Studio で実測）。
#    uv は候補が非ゼロ終了すれば素通りして managed python に進む。
for arg in "$@"; do
  [[ "$arg" == *get_interpreter_info* ]] && exit 1
done

# 3. plugin の hook（security-guidance は python を `-c ""` で probe する）は managed python で直接動かす。
#    `uv run` に渡さないのは、hook の cwd が project の中だと、hook のたびに .venv を作り依存を入れるため。
if [[ -n "${CLAUDE_PLUGIN_ROOT:-}" ]]; then
  py="$(uv python find --managed-python --no-project 2>/dev/null)" && exec "$py" "$@"
fi

# 4. python project の中なら、その .venv の python で動かす。.venv が無ければ uv run が作る。
#    only-managed は、シムを通らずに起動したセッションでも uv に PATH の python（このガード）を探させないため。
dir="$PWD"
while [[ "$dir" != "/" && "$dir" != "$HOME" ]]; do
  if [[ -f "$dir/pyproject.toml" || -f "$dir/uv.lock" ]]; then
    [[ -x "$dir/.venv/bin/$prog" ]] && exec "$dir/.venv/bin/$prog" "$@"
    UV_PYTHON_PREFERENCE=only-managed exec uv run --project "$dir" "$prog" "$@"
  fi
  dir="$(dirname "$dir")"
done

# 5. project の外では uv の managed python で動かす。
UV_PYTHON_PREFERENCE=only-managed exec uv run --no-project "$prog" "$@"

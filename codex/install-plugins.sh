#!/usr/bin/env bash
# Codex プラグインを marketplaces.txt / plugins.txt の希望状態へ冪等に同期する。
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
marketplaces_file="$script_dir/marketplaces.txt"
plugins_file="$script_dir/plugins.txt"

if ! command -v codex >/dev/null 2>&1; then
  echo "codex command not found, skipping plugin installation" >&2
  exit 0
fi

# openai-curated / openai-primary-runtime / openai-bundled は Codex 組み込みで
# 登録不要。サードパーティ（例: DietrichGebert/ponytail）はここで明示的に登録する。
if [ -f "$marketplaces_file" ]; then
  while IFS= read -r marketplace; do
    case "$marketplace" in
      ""|\#*)
        continue
        ;;
    esac

    echo "ensuring Codex marketplace: $marketplace"
    codex plugin marketplace add "$marketplace" >/dev/null
  done < "$marketplaces_file"
fi

if [ ! -f "$plugins_file" ]; then
  echo "Codex plugin list not found, skipping: $plugins_file" >&2
  exit 0
fi

git_plugin_is_current() {
  local plugin="$1" name="${1%@*}" marketplace="${1##*@}" version url ref clone latest
  local cache="${CODEX_HOME:-$HOME/.codex}/plugins/cache/$marketplace/$name"
  compgen -G "$cache/*/.git" >/dev/null || return 1

  IFS=$'\t' read -r version url ref < <(
    codex plugin list --json -m "$marketplace" </dev/null | jq -r --arg id "$plugin" '
      .installed[]
      | select(.pluginId == $id and .enabled and .source.source == "git")
      | [.version, .source.url, (if .source.ref then "refs/heads/" + .source.ref else "HEAD" end)]
      | @tsv'
  ) || return 1

  clone="$cache/$version"
  [ -d "$clone/.git" ] || return 1
  latest="$(git ls-remote "$url" "$ref" </dev/null | cut -f1)" || return 1
  [ -n "$latest" ] && [ "$(git -C "$clone" rev-parse HEAD)" = "$latest" ]
}

while IFS= read -r plugin; do
  case "$plugin" in
    ""|\#*)
      continue
      ;;
  esac

  if git_plugin_is_current "$plugin"; then
    echo "Codex plugin is up to date: $plugin"
    continue
  fi

  echo "ensuring Codex plugin: $plugin"
  codex plugin add "$plugin" --json >/dev/null
done < "$plugins_file"

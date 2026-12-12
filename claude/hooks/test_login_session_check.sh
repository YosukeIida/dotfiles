#!/usr/bin/env bash
set -u
hook="$(cd "$(dirname "$0")" && pwd)/login-session-check.sh"
t="$(mktemp -d)"
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/aqua" "$t/dead"
printf '#!/bin/sh\necho Aqua\n' >"$t/aqua/launchctl"
printf '#!/bin/sh\necho "Could not get manager name." >&2\nexit 153\n' >"$t/dead/launchctl"
chmod +x "$t/aqua/launchctl" "$t/dead/launchctl"

fail=0
input='{"session_id":"abc-123","hook_event_name":"SessionStart"}'
out=$(printf '%s' "$input" | PATH="$t/aqua:$PATH" bash "$hook")
[ -z "$out" ] || { echo "NG: Aquaでは何も出さないはず: $out"; fail=1; }
out=$(printf '%s' "$input" | PATH="$t/dead:$PATH" bash "$hook")
printf '%s' "$out" | python3 -I -c 'import json,sys; c=json.load(sys.stdin)["hookSpecificOutput"]["additionalContext"]; assert "claude --resume abc-123" in c and "codex resume abc-123" in c' \
  || { echo "NG: 終了したセッションでは警告のJSONを出すはず: $out"; fail=1; }
[ "$fail" = 0 ] && echo ok

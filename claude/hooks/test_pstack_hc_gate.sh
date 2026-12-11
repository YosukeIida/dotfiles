#!/usr/bin/env bash
set -u
gate="$(cd "$(dirname "$0")" && pwd)/pstack-hc-gate.sh"
t="$(mktemp -d)"
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/home/.claude/skills/pstack-hc" "$t/bin"
touch "$t/home/.claude/skills/pstack-hc/SKILL.md"
printf '#!/bin/sh\n' >"$t/bin/hc" && chmod +x "$t/bin/hc"

printf '%s\n' '{"type":"user","message":{"role":"user","content":"<command-message>pstack:poteto-mode</command-message>\n<command-name>/pstack:poteto-mode</command-name>"}}' >"$t/slash.jsonl"
printf '%s\n' '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Skill","input":{"skill":"pstack:swarm"}}]}}' >"$t/skill.jsonl"
printf '%s\n' '{"type":"user","message":{"content":[{"type":"tool_result","content":"\"content\":\"<command-message>pstack:poteto-mode</command-message>\n<command-name>/pstack:poteto-mode</command-name> \"skill\":\"pstack:swarm\""}]}}' >"$t/quoted.jsonl"
printf '%s\n' '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Skill","input":{"skill":"pstack:setup-pstack"}}]}}' >"$t/setup.jsonl"

fail=0
run() {
  local want="$1" name="$2" hcid="$3" out
  out="$(printf '{"transcript_path":"%s/%s.jsonl"}' "$t" "$name" | HOME="$t/home" PATH="$t/bin:$PATH" HC_TERMINAL_ID="$hcid" bash "$gate")"
  case "$want:$out" in
    deny:*'"deny"'* | allow:) ;;
    *) echo "NG: $name (HC_TERMINAL_ID=$hcid) は $want のはず: $out"; fail=1 ;;
  esac
}
run deny slash t1
run deny skill t1
run allow quoted t1
run allow setup t1
run allow missing t1
run allow slash ""
[ "$fail" = 0 ] && echo ok
exit "$fail"

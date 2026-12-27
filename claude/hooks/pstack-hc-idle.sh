#!/usr/bin/env bash
set -u
[ -n "${HC_TERMINAL_ID:-}" ] && [ -f "$HOME/.claude/skills/pstack-hc/SKILL.md" ] && command -v hc >/dev/null && command -v backlog >/dev/null || exit 0
input="$(cat)"
[ "$(jq -r '.stop_hook_active' <<<"$input")" = false ] || exit 0
tp="$(jq -r '.transcript_path // empty' <<<"$input")"
[ -f "$tp" ] && grep -oE '("content":"<command-message>|"skill":")pstack:[a-z-]+' "$tp" | grep -qv ':setup-pstack$' || exit 0

turn="$(grep '"origin":{"kind":' "$tp" | jq -r 'select(.type == "user" and (.isSidechain | not)) |
  if .origin.kind == "human" and (.message.content | tostring | startswith("<hc from=") | not) then "human" else "event" end' 2>/dev/null | tail -n 1)"
[ "$turn" = event ] || exit 0

common="$(git -C "${CLAUDE_PROJECT_DIR:-.}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || exit 0
cd "$(dirname "$common")" && [ -d backlog ] || exit 0

terminals="$(hc ls --json)" || exit 0
[ "$(jq -r --arg me "$HC_TERMINAL_ID" '.terminals[] | select(.address == $me) | .labels["pstack-dispatch"] // empty' <<<"$terminals")" != off ] || exit 0
live="$(jq -c --arg me "$HC_TERMINAL_ID" '[.terminals[] | select(.parent == $me and .state == "live" and ((.status.state? // "working") | IN("idle", "done", "blocked", "error") | not))]' <<<"$terminals")" || exit 0
free=$((3 - $(jq '[.[] | select(.labels["pstack-hc-write"] == "1")] | length' <<<"$live")))
[ "$free" -gt 0 ] || exit 0

running="$(jq -c --argjson live "$live" '[$live[].name // empty] + [.background_tasks[]? | select(.status == "running") | .description // empty] | map(ascii_downcase)' <<<"$input")"
tasks="$(backlog task list -s "To Do" --ready --sort priority --json | jq -r --argjson running "$running" '.tasks[]
  | select((.priority // "" | ascii_downcase) | IN("high", "medium"))
  | select([.labels[] | select(startswith("hold:")) | ltrimstr("hold:") | ascii_downcase | . as $h | $h == "user" or ($running | any(contains($h)))] | any | not)
  | "- \(.id) [\(.priority)] \(.title)"')" || exit 0
[ -n "$tasks" ] || exit 0

jq -n --arg r "pstack-hc: 書く子の枠が${free}つ空いていて，まだ判断していない着手可能なtaskがある．
${tasks}
1件ずつ，次のどちらかにしてから止まる．判断はpstackのthroughput checkpointの基準で行い，並列にできないものを無理に出さない．計算機の負荷は保留の理由にしない．
- 子に出す（枠の数まで．残りは次に枠が空いたときに判断する）
- 保留する．理由の書き方は~/.claude/skills/pstack-hc/references/backlog.mdの「保留」に従う" '{decision: "block", reason: $r}'

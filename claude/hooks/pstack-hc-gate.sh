#!/usr/bin/env bash
skill="$HOME/.claude/skills/pstack-hc/SKILL.md"
[ -n "${HC_TERMINAL_ID:-}" ] && [ -f "$skill" ] && command -v hc >/dev/null || exit 0
tp="$(jq -r '.transcript_path // empty')"
[ -f "$tp" ] && grep -oE '("content":"<command-message>|"skill":")pstack:[a-z-]+' "$tp" | grep -qv ':setup-pstack$' || exit 0
jq -n --arg r "pstack-hc: このセッションではpstackのskillを起動したので，subagentをAgent toolではなくherdr-coreの端末で起動する．${skill}を読み，今のAgent呼び出しのbrief・subagent_type・model・effort・isolationを，そこに書かれた手順でscripts/spawn.shに渡す．" \
  '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'

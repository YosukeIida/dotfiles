#!/usr/bin/env bash
# SessionEnd hook: このセッションの端末（HC_TERMINAL_ID）から peek-hc-agent で起動した agent を閉じる。
# 端末の子を全部は閉じない。pstack-hc の子など、peek-hc-agent が起動していない子があるため、
# peek-hc-agent が付ける label（peek-hc-agent=1）の子だけを対象にする。
[ -n "$HC_TERMINAL_ID" ] && command -v hc >/dev/null || exit 0
hc ls --json 2>/dev/null |
  jq -r --arg p "$HC_TERMINAL_ID" '.terminals[] | select(.parent == $p) | .address' |
  while read -r t; do
    hc get "$t" --json 2>/dev/null | jq -e '.labels["peek-hc-agent"] == "1"' >/dev/null && hc kill "$t" >/dev/null 2>&1
  done
exit 0

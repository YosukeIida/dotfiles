#!/usr/bin/env bash
set -u
hook="$(cd "$(dirname "$0")" && pwd)/pstack-hc-idle.sh"
t="$(mktemp -d)"
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/home/.claude/skills/pstack-hc" "$t/bin" "$t/repo/backlog" "$t/plain"
touch "$t/home/.claude/skills/pstack-hc/SKILL.md"
git -C "$t/repo" init -q
git -C "$t/plain" init -q
cat >"$t/bin/hc" <<EOF
#!/bin/sh
label=; [ "\$2" != --label ] || label="\$3"
jq --arg l "\$label" '.terminals |= map(select(\$l == "" or (.labels | to_entries | any("\\(.key)=\\(.value)" == \$l))) | del(.labels))' "$t/hc.json"
EOF
printf '#!/bin/sh\ncat "%s/backlog.json"\n' "$t" >"$t/bin/backlog"
chmod +x "$t/bin/hc" "$t/bin/backlog"

start='{"type":"user","origin":{"kind":"human"},"message":{"content":"<command-message>pstack:poteto-mode</command-message>"}}'
event='{"type":"user","origin":{"kind":"task-notification"},"message":{"content":"<task-notification>"}}'
human='{"type":"user","origin":{"kind":"human"},"message":{"content":"今どう？"}}'
hcmsg='{"type":"user","origin":{"kind":"human"},"message":{"content":"<hc from=\"t2\">TASK-1を足した</hc>"}}'
result='{"type":"user","message":{"content":[{"type":"tool_result","content":"\"origin\":{\"kind\":\"human\"}"}]}}'
printf '%s\n' "$start" "$event" "$result" >"$t/event.jsonl"
printf '%s\n' "$start" "$event" "$human" >"$t/human.jsonl"
printf '%s\n' "$start" "$hcmsg" >"$t/hcmsg.jsonl"
printf '%s\n' "$event" >"$t/nopstack.jsonl"

child() { printf '{"address":"c%s","parent":"t1","name":"%s","state":"live","status":%s,"labels":{"pstack-hc-write":"%s"}}' "$1" "$2" "$3" "$4"; }
hc() { local IFS=,; printf '{"terminals":[%s]}' "$*" >"$t/hc.json"; }
tasks() { local IFS=,; printf '{"tasks":[%s]}' "$*" >"$t/backlog.json"; }
task() { printf '{"id":"%s","title":"x","priority":%s,"labels":[%s]}' "$1" "$2" "${3:-}"; }
me='{"address":"t1","parent":null,"state":"live","labels":{}}'
w='"working"'
high="$(task TASK-1 '"high"')"

fail=0
run() {
  local want="$1" label="$2" tr="${3:-event}" active="${4:-false}" repo="${5:-repo}" bg="${6:-[]}" out
  out="$(printf '{"transcript_path":"%s/%s.jsonl","stop_hook_active":%s,"background_tasks":%s}' "$t" "$tr" "$active" "$bg" |
    HOME="$t/home" PATH="$t/bin:$PATH" HC_TERMINAL_ID=t1 CLAUDE_PROJECT_DIR="$t/$repo" bash "$hook" 2>&1)"
  case "$want:$out" in
    allow:) ;;
    allow:*) echo "NG: $label は止めないはず: $out"; fail=1 ;;
    *) grep -q '"block"' <<<"$out" && grep -q "$want" <<<"$out" || { echo "NG: $label は $want を挙げて止めるはず: $out"; fail=1; } ;;
  esac
}

hc "$me"; tasks "$high"
run TASK-1 'workerが0'
run TASK-1 'hc sendの知らせで始まった回' hcmsg
run allow 'userの発言で始まった回' human
run allow 'hookで続けた回' event true
run allow 'pstackを使わないセッション' nopstack
run allow 'backlogの無いrepo' event false plain
hc "$me" "$(child 1 a "$w" 1)"; run '4つ空いて' '実装workerが1つ走っている'
hc "$me" "$(child 1 a "$w" 1)" "$(child 2 b null 1)" "$(child 3 c "$w" 1)" "$(child 4 d "$w" 1)" "$(child 5 e "$w" 1)"; run allow '実装workerが5つ'
hc "$me" "$(child 1 a '"done"' 1)" "$(child 2 b "$w" 1)" "$(child 3 c "$w" '')" "$(child 4 d "$w" 1)"; run '3つ空いて' '止まったworkerと読み取り専用のworkerは数えない'
hc "${me/\{\}/{\"pstack-dispatch\":\"off\"\}}"; run allow '中断中'
hc "$me"
tasks; run allow 'taskが無い'
tasks "$(task TASK-1 '"low"')" "$(task TASK-2 null)"; run allow 'Lowと優先度なし'
tasks "$(task TASK-1 '"medium"' '"hold:VM"')"
run TASK-1 '保留の相手が終わった'
tasks "$(task TASK-1 '"high"' '"hold:user"')"; run allow 'userの判断待ち'
tasks "$(task TASK-1 '"medium"' '"hold:VM"')"
run allow '保留の相手がbackgroundで動いている' event false repo '[{"status":"running","description":"Run the vm suite"}]'
hc "$me" "$(child 1 verify-vm-1 "$w" '')"; run allow '保留の相手のworkerが動いている'
[ "$fail" = 0 ] && echo ok
exit "$fail"

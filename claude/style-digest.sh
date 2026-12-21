#!/usr/bin/env bash
# セッションのtranscript（jsonl）の未処理範囲から，userが表現・文体を修正した箇所を抽出し，
# style-guideの受信箱（inbox.md）に1行ずつ追記する．蒸留済みのreferences/*.mdには直接追記しない．
# commitはしない．inbox.mdの行は定期棚卸しでuserが確認し，references/*.mdへ統合した後に削除する．
# 処理済み行は$STATE/cursor.tsv，トークンと時間は$STATE/log.tsvに残す．
# 既存規則または常駐指示「文体」節があるのに同じ修正を受けた箇所は，$STATE/recurrence.tsvに残す．
#
# 使い方: style-digest.sh <transcript.jsonl> [--dry-run]
#   --dry-run: claudeに渡す抜き書きを$STATE/dry-run.txtに書き出すだけで，claudeは呼ばない
set -euo pipefail

G="${STYLE_GUIDE_DIR:-$HOME/.claude/skills/style-guide}"
REFS="$G/references"
INBOX="$G/inbox.md"
REF_FILES="core phrasing email slides grant paper-ja"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/style-digest"
RESIDENT="${STYLE_DIGEST_RESIDENT:-$HOME/.claude/CLAUDE.md}"
MODEL="${STYLE_DIGEST_MODEL:-sonnet}"
# 直前の返答とuserの発言を，それぞれ何文字まで渡すか．返答は末尾を残す（修正されるのは末尾の文面が多い）
TRUNC="${STYLE_DIGEST_TRUNC:-3000}"

jsonl="${1:?transcriptのjsonlを渡す}"
dry=0; [ "${2:-}" = "--dry-run" ] && dry=1
[ -f "$jsonl" ] || { echo "見つからない: $jsonl" >&2; exit 1; }
[ -f "$INBOX" ] || { echo "見つからない: $INBOX" >&2; exit 1; }
for t in $REF_FILES; do [ -f "$REFS/$t.md" ] || { echo "見つからない: $REFS/$t.md" >&2; exit 1; }; done
sid=$(basename "$jsonl" .jsonl)
mkdir -p "$STATE"
touch "$STATE/cursor.tsv" "$STATE/log.tsv"

start=$(awk -F'\t' -v s="$sid" '$1==s{n=$2} END{print n+0}' "$STATE/cursor.tsv")
total=$(wc -l < "$jsonl" | tr -d ' ')
[ "$start" -ge "$total" ] && { echo "$sid: 未処理の行なし"; exit 0; }

advance() {
  awk -F'\t' -v s="$sid" '$1!=s' "$STATE/cursor.tsv" > "$STATE/cursor.tmp"
  printf '%s\t%s\n' "$sid" "$total" >> "$STATE/cursor.tmp"; mv "$STATE/cursor.tmp" "$STATE/cursor.tsv"
}

# userの発言ごとに，その直前のagentの返答（テキストのみ）と組にして並べる．
# toolの結果・hookやcommandの出力・compactionの要約はuserの発言として数えない
excerpt=$(tail -n +"$((start + 1))" "$jsonl" | jq -nrR --argjson base "$start" --argjson t "$TRUNC" '
  foreach (inputs | [(try fromjson catch null), input_line_number]) as [$e, $ln]
    ({a: "", out: null};
     .out = null
     | if $e == null or ($e.isSidechain // false) or ($e.isMeta // false) then .
       elif $e.type == "assistant" then
         .a += ([$e.message.content[]? | select(.type == "text") | .text] | join("\n"))
       elif $e.type == "user" and (($e.isCompactSummary // false) | not) then
         ($e.message.content) as $c
         | ((if ($c|type) == "string" then $c else ([$c[]? | select(.type == "text") | .text] | join("\n")) end)
            | gsub("<system-reminder>[\\s\\S]*?</system-reminder>"; "") | gsub("^\\s+|\\s+$"; "")) as $u
         | if $u == "" or ($u | test("^(<pasted_content[^>]*>\\s*)?(<hc[ >]|<agent-message|Another Claude session sent a message|<local-command|<command-|<task-notification|<bash-|Base directory for this skill|\\[Request interrupted|This session is being continued)")) then .
           else .out = "@@ L\($ln + $base)\n[直前の返答]\n\(.a[-$t:])\n[user]\n\($u[0:$t])\n" | .a = "" end
       else . end;
     .out // empty)')

if [ "$dry" = 1 ]; then printf '%s' "$excerpt" > "$STATE/dry-run.txt"; wc -c "$STATE/dry-run.txt"; exit 0; fi
[ -n "$excerpt" ] || { advance; echo "$sid: userの発言なし"; exit 0; }

prompt=$(cat <<'EOF'
あなたは文体規則集の抽出役である．stdinはcoding agentとの会話の抜き書きで，「@@ L<行番号>」ごとに[直前の返答]（agentの返答末尾）と[user]（直後のuserの発言）が並ぶ．

userがagentの文章の表現・語彙・文体・構成・視覚設計を具体的に修正した箇所，または修正方針を明示した箇所のみを抽出し，他文書にも再利用できる規則候補にする．次は抽出しない．
- 内容・事実・数値の訂正，作業指示，仕様・設計判断
- 文体以外の作業作法・ツール出力形式・コミュニケーション運用（wrap-up提示，HTMLチェックボックス，Slackのコードブロック，回答待ち一覧，task記述，PRレビュー返信など．これらはexperienceの管轄）
- 特定案件・特定個人・特定UI画面・特定DBに閉じた固有名や呼称
- 他の文章に一般化できないその場限りの言い換え
- 下記の常駐指示・既存規則・受信箱（inbox）に既に含まれる規則
- agentが提案しuserが承認しただけのもの

出力は1件1行で次の形式のみとする．前置きや説明は書かない．抽出対象が無ければ「なし」とだけ出力する．
文体要件: 句読点は「，」「．」とし，半角数字・英字と和文の間に空白を入れない．和語に開いた表現（「確かめる」「要らない」「そろえる」等）を避け，実務の書き言葉で記述する．
- [候補先] 【場面】どう書くかを肯定形で簡潔に記述する（NG: 修正前の表現）．理由1文．〔transcript:SID8#L<根拠にした@@の行番号>〕

候補先は次から1つを選ぶ．
- phrasing: ジャンル横断の表記・語彙・文体・構成
- email: メール全般に限る規則
- slides: スライド・ゼミ資料・発表台本に限る規則
- grant: 研究費・起業支援などの申請書に限る規則
- paper-ja: 日本語学術原稿（論文・予稿）に限る規則

これとは別に，常駐指示または既存規則があるのに守られなかった修正を1件1行で出力する．常駐指示に該当する修正が既存規則に無い新たな規則候補でもある場合は，上の候補行も併せて出力する．
[再発] 〔守られなかった規則〕 修正前の表現 → 修正後の表現 〔transcript:SID8#L<根拠にした@@の行番号>〕
〔守られなかった規則〕には，常駐指示なら〔常駐〕，既存規則なら〔<ファイル名>:<該当項目名>〕（例: 〔phrasing:表現を開かない（3つの型と線引き）〕）を書く．

常駐の規則:
RESIDENT_RULES

既存の規則（蒸留済み）と未確認の受信箱:
EOF
)
prompt="${prompt//SID8/${sid:0:8}}"
resident=$(awk '/^## 文体/{f=1;next} /^## /{f=0} f' "$RESIDENT")
[ -n "$resident" ] || { echo "常駐の「文体」の節が見つからない: $RESIDENT" >&2; exit 1; }
prompt="${prompt//RESIDENT_RULES/"$resident"}"
for t in $REF_FILES; do prompt+=$'\n\n'"## [$t]"$'\n'"$(cat "$REFS/$t.md")"; done
prompt+=$'\n\n'"## [inbox]"$'\n'"$(cat "$INBOX")"

t0=$(date +%s)
# 子のclaudeはツールを持たず，transcriptを残さず，userの設定とhookを読まない
out=$(cd "$STATE" && echo "$excerpt" | claude -p "$prompt" \
        --model "$MODEL" --tools "" --no-session-persistence --output-format json \
        --setting-sources project --strict-mcp-config)
secs=$(( $(date +%s) - t0 ))
[ "$(echo "$out" | jq -r '.is_error')" = "false" ] || { echo "$out" >&2; exit 1; }

result=$(echo "$out" | jq -r '.result')
n=0
added=$(printf '%s\n' "$result" | grep -E '^- \[(phrasing|email|slides|grant|paper-ja)\] 【.+〕$' | grep -F '〔transcript:' || true)
if [ -n "$added" ]; then
  printf '%s\n' "$added" >> "$INBOX"
  n=$(printf '%s\n' "$added" | grep -c .)
fi
recurred=$(printf '%s\n' "$result" | grep -E '^\[再発\] 〔(常駐|(phrasing|core|email|slides|grant|paper-ja):[^〕]+)〕 .+〔transcript:.+〕$' | sed 's/^\[再発\] //' || true)
[ -z "$recurred" ] || printf '%s\n' "$recurred" | sed "s/^/$(date +%Y-%m-%d)	/" >> "$STATE/recurrence.tsv"
printf '%s\t%s\tL%s-L%s\t%s\t%s\t%s\t%s\t%s\n' "$(date +%Y-%m-%dT%H:%M)" "$sid" "$((start + 1))" "$total" \
  "${#excerpt}" \
  "$(echo "$out" | jq -r '[.usage.input_tokens, .usage.cache_creation_input_tokens, .usage.cache_read_input_tokens]|map(.//0)|add')" \
  "$(echo "$out" | jq -r '.usage.output_tokens // 0')" "$(echo "$out" | jq -r '.total_cost_usd // 0')" "$secs" >> "$STATE/log.tsv"
advance
echo "$sid: inboxへ${n}件を追記，再発 $(printf '%s' "$recurred" | grep -c . || true) 件"

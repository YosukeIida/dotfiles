#!/usr/bin/env bash
# SessionStart hook: experience/（判断レシピの正本）から現在の作業 dir 向けの
# 1行索引を合成し、~/.claude/experience-index.md に生成する。
# context への注入はしない — 配送は ~/.claude/CLAUDE.md の @import 行が担う
# （Memory files 枠は compaction 後も disk から再注入されるため）。
#
# 他環境への導入（このスクリプトは self-contained）:
#   1. EXPERIENCE_DIR 環境変数に experience/ の絶対パスを設定（未設定なら何もしない）
#   2. settings.json の SessionStart（matcher: startup|resume|clear|compact）にこのスクリプトを登録
#   3. ~/.claude/CLAUDE.md に1行:「経験知の索引: @~/.claude/experience-index.md を意思決定の前に読むこと」
#   4. （任意）Codex: hooks の session_start に同スクリプトを登録すると同じ索引が使える
# dir 名の解決は $EXPERIENCE_MANIFEST（manifest.tsv 形式:
# "<repo相対パス>\t<短名>"）があればそれを、無ければ git root の basename を使う。
#
# 脱出口: EXPERIENCE_INJECT=off
set -u

[ "${EXPERIENCE_INJECT:-on}" = "off" ] && exit 0
EXP="${EXPERIENCE_DIR:-}"
[ -n "$EXP" ] && [ -d "$EXP" ] || exit 0

OUT="$HOME/.claude/experience-index.md"

# --- 現在の dir の短名を解決する ---
# worktree でも本体の repo の名前で引く（worktree のディレクトリ名は作業の単位の名前）
common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
case "$common" in */.git) root=${common%/.git} ;; *) root=$(git rev-parse --show-toplevel 2>/dev/null || pwd) ;; esac
short=$(basename "$root")
manifest="${EXPERIENCE_MANIFEST:-}"
if [ -n "$manifest" ] && [ -f "$manifest" ]; then
  # manifest は "workspace/github.com/owner/repo<TAB>短名"。パス境界つきの最長一致で引く
  # （dotfiles が dotfiles-private の前方一致で先に当たるのを防ぐ）
  m=$(awk -F'\t' -v r="$root/" 'index(r, $1 "/") && length($1) > best { best = length($1); m = $2 } END { print m }' "$manifest")
  [ -n "$m" ] && short="$m"
fi

# --- GROUPS.md から結合相手の dir を解決する（対称） ---
# HTML コメント（複数行含む）・見出し・フェンスを落とした残りの行を宣言として読む
dirs="global $short"
groups="$EXP/GROUPS.md"
if [ -f "$groups" ]; then
  decl=$(sed '/<!--/,/-->/d' "$groups" | grep -vE '^\s*(#|```)' | grep -v '^\s*$' || true)
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    case ",$(echo "$line" | tr -d ' ')," in
      *",$short,"*) dirs="$dirs $(echo "$line" | tr ',' ' ')" ;;
    esac
  done <<< "$decl"
fi
# 重複除去
dirs=$(printf '%s\n' $dirs | awk '!seen[$0]++')

# --- 索引を合成する ---
tmp=$(mktemp)
{
  echo "<!-- 機械生成: experience-inject.sh が SessionStart ごとに更新する。手で編集しない -->"
  echo "# 経験知の索引（現役レコードのみ・詳細は各ファイルを Read）"
  echo ""
  echo "本文は \`${EXP}/<括弧の中の名前>/<名前>.md\` にある．場面の付いた行は，その場面になると hook（knowledge-recall.py）が判断・Why・前提を差し込む．差し込まれていなくても今の作業に当てはまりそうなら，本文をReadしてから判断する．場面の無い行は判断の全文を載せている．"
  echo ""
} > "$tmp"

# 未 wrap-up のセッションと style-guide の受信箱の件数を，返答の末尾の1行にまとめて通知する
# （消し込みは /wrap-up と style-guide の棚卸しの担当）
notes=()
queue="$EXP/.queue.tsv"
if [ -s "$queue" ]; then
  notes+=("未 wrap-up のセッションが $(wc -l < "$queue" | tr -d ' ') 件ある（${queue}）")
fi
style_inbox="${STYLE_GUIDE_DIR:-$HOME/.claude/skills/style-guide}/inbox.md"
if [ -f "$style_inbox" ]; then
  sn=$(grep -cE '^- \[' "$style_inbox" || true)
  [ "${sn:-0}" -gt 0 ] && notes+=("style-guideの受信箱に未確認の表現修正候補が${sn}件ある（${style_inbox}）")
fi
if [ ${#notes[@]} -gt 0 ]; then
  joined=$(printf '／%s' "${notes[@]}")
  echo "> 作業の完了を報告する返答の末尾に，次をまとめて1行で書く（userに質問しない）: ${joined#／}" >> "$tmp"
  echo "" >> "$tmp"
fi

for d in $dirs; do
  dir="$EXP/$d"
  [ -d "$dir" ] || continue
  for f in "$dir"/*.md; do
    [ -f "$f" ] || continue
    name=$(basename "$f" .md)
    # frontmatter から type と when-*、本文から 判断/確度 の1行を引く
    fm=$(sed -n '/^---$/,/^---$/p' "$f")
    type=$(printf '%s\n' "$fm" | awk -F': *' '$1=="type"{print $2; exit}')
    conf=$(grep -m1 -oE '\*\*確度\*\*: *[SAB]' "$f" | grep -oE '[SAB]$')
    when() { printf '%s\n' "$fm" | sed -n "s/^when-$1: *['\"]\(.*\)['\"] *\$/\1/p"; }
    scene=$(w=$(when words); p=$(when paths); c=$(when commands)
            printf '%s%s%s' "$w" "${p:+ / パス: $p}" "${c:+ / コマンド: $c}")
    if [ -n "$scene" ]; then
      # 場面が合えば hook が本文を差し込むので、索引には名前と場面だけを載せる
      echo "- [${type:-note}/${conf:-B}] ${name}（${d}） — 場面: ${scene# / }" >> "$tmp"
      continue
    fi
    desc=$(grep -m1 -E '^\*\*判断\*\*:' "$f" | sed 's/^\*\*判断\*\*: *//')
    [ -n "$desc" ] || desc=$(sed -n '/^---$/,/^---$/!p' "$f" | grep -m1 -vE '^\s*$|^#' | head -c 120)
    echo "- [${type:-note}/${conf:-B}] ${name}（${d}） — ${desc}" >> "$tmp"
  done
done

mkdir -p "$HOME/.claude"
mv "$tmp" "$OUT"
exit 0

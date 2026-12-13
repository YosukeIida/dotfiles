#!/usr/bin/env bash
# 外部の公開ソース由来 skill を agents/skills/ に vendor するスクリプト。
# gist だけでなく通常の GitHub repo 由来も扱うため sync-external-skills.sh という
# 名前にしている（旧名 sync-gist-skills.sh。2026-08 に repo 由来の比重が増えたため改名）。
#
# 扱う2系統:
#   1. gist 由来（cognitive-rhythm-writing / japanese-tech-writing）
#      → clone して SKILL.md をコピーする。REV_* で pin。
#   2. repo 内の SKILL.md 由来（下の sync_repo_file で取るもの）
#      → gh api で1ファイルだけ取得し、ローカルのパッチと vendor-* metadata を注入する。
#        gh skill install は使えない: 発見に `<name>/SKILL.md` のディレクトリ構造を要求し、
#        リポジトリ直下の裸の SKILL.md を認識しない（`gh skill preview` が
#        "no standard skills found" を返す。2026-07 実測）。
#        writing-quotation（mathbullet/skills）は marketplace 構造の repo だが、
#        `/plugin install` は使わない（~/.claude の mutable state に入り、
#        nix/dotfiles の宣言的管理から外れるため。判断は dotfiles/AGENTS.md 参照）。
#        autoUpdate の plugin にもしない（2026-11-22 に検討して見送り）: upstream は plugin.json と
#        marketplace.json の version を 1.0.0 から上げておらず（SKILL.md は 10/17・10/18 に変更済み）、
#        Claude Code は version の文字列で更新を判定するため、自動更新が届かない見込みである。
#        Codex 用の plugin 定義も無く、移すと Codex から skill が消える。
#        domain-modeling は SKILL.md から ADR-FORMAT.md / GLOSSARY-FORMAT.md を相対参照
#        するため、この2ファイルも extra_files で同じ rev から一緒に vendor する。
#        gws-multi-account（devxoul/gws-multi-account）も同じ理由:
#        本体は Bun/npm でビルドする Claude Code plugin（PreToolUse hook が
#        `node hooks/hook.js` を実行）だが、`/plugin install` は上記と同じ理由に加えて
#        node をグローバル PATH に常駐させる必要が生じ no-language-runtime-in-base-env と衝突するため
#        使わない。hook.js は依存を全部バンドルした単一ファイルなので、skill 本体
#        （SKILL.md + references/auth-login.md）と一緒に hooks/hook.js だけを
#        extra_files で vendor し、PreToolUse からは GWS_MULTI_ACCOUNT_NODE
#        （nix pin 済み node、nix/home/packages.nix）経由で実行する。
#        extra_files はディレクトリ構造を持つため（references/・hooks/）、
#        従来の「basename だけコピー」ではなく `repo相対パス:vendor先相対パス`
#        の形式でも指定できるよう sync_repo_file を拡張してある。
#
# なぜ vendor か: cognitive-rhythm-writing が
# `../japanese-tech-writing/SKILL.md` を相対参照する依存関係を持つ。
# Nix (agent-skills-nix 等) で各 skill を個別の derivation として配備すると、
# シンボリックリンクを辿った後の物理的な `..` が正しい兄弟ディレクトリに
# 戻らず相対参照が壊れる（実測で確認済み）。git 管理された実ディレクトリを
# postActivation の _link で1回だけ symlink する方式なら、`..` は正しく
# git checkout 内の兄弟ディレクトリに戻るため問題が起きない。
#
# 更新手順:
#   1. 下記の REV_* を更新したい gist/commit の最新 hash に書き換える
#   2. ./sync-external-skills.sh を実行
#   3. git diff で内容を目視確認（外部コンテンツなので必須）
#   4. commit
#
# 更新確認のみ（変更はしない）:
#   ./sync-external-skills.sh --check

set -euo pipefail

REV_COGNITIVE_RHYTHM="a3b1e26beced71d582e13314fb6f5b179b023c76"
REV_JAPANESE_TECH_WRITING="8f2d57610a73efc97d743c9b0b0ecb1002e09fa4"

GIST_COGNITIVE_RHYTHM="https://gist.github.com/k16shikano/eb2929f13ed19c97188393d297be8432"
GIST_JAPANESE_TECH_WRITING="https://gist.github.com/k16shikano/fd287c3133457c4fd8f5601d34aa817d"

# repo 直下 SKILL.md 由来。SKILL.md を最後に変更した commit で pin する
# （リポジトリの HEAD ではない。活発な repo なので HEAD で pin すると無関係な
# commit で「更新あり」になる）。更新確認は agent-skills-outdated が
# vendor-* metadata を読んで行う。

# writing-quotation: 引用ブロックの書式規約（Bash等のツール呼び出しを一切含まない
# 純粋な書式ガイドなので allowed-tools は付けない）。
WRITING_QUOTATION_REPO="mathbullet/skills"
WRITING_QUOTATION_PATH="plugins/writing-quotation/skills/writing-quotation/SKILL.md"
WRITING_QUOTATION_REV="3b039715d24b401eb3495dd4154ce9b6f39b3c68"

# grill-me系（mattpocock/skills）。3 skill は依存関係がある:
#   grill-with-docs → /grilling + /domain-modeling に一行委譲
# 各 REV は該当 SKILL.md を最後に変更した commit（HEAD ではない。理由は上と同じ）。

# grilling: interview の共通原始単位。upstream に disable-model-invocation は無く、
# 単体でも自動発動する。パッチ不要。
GRILLING_REPO="mattpocock/skills"
GRILLING_PATH="skills/productivity/grilling/SKILL.md"
GRILLING_REV="1fffdf0c54d934d4cde43044cdf7477ec5284dfd"

# domain-modeling: GLOSSARY.md（2026-10 に upstream が CONTEXT.md から改名）/ ADR の執筆規律。SKILL.md 本文が同ディレクトリの
# ADR-FORMAT.md / GLOSSARY-FORMAT.md を相対参照するため、この2ファイルも一緒に vendor
# しないと壊れる（agents/openai.yaml は別インターフェース向けの metadata なので不要）。
DOMAIN_MODELING_REPO="mattpocock/skills"
DOMAIN_MODELING_PATH="skills/engineering/domain-modeling/SKILL.md"
DOMAIN_MODELING_EXTRA="skills/engineering/domain-modeling/ADR-FORMAT.md skills/engineering/domain-modeling/GLOSSARY-FORMAT.md"
DOMAIN_MODELING_REV="de544d8daf3a6da0c6e55fee8b0c136bef0b1b8e"

# grill-with-docs: 上記2つへの一行委譲オーケストレータ。upstream の
# `disable-model-invocation: true` を strip_pattern で落とし、
# 自作 skill 全体の方針（disable-model-invocation を使わず自動発動を保つ）に揃える。
GRILL_WITH_DOCS_REPO="mattpocock/skills"
GRILL_WITH_DOCS_PATH="skills/engineering/grill-with-docs/SKILL.md"
GRILL_WITH_DOCS_REV="447ca70872026d5b79d6073a546dac082117fed7"

# gws-multi-account: `gws`（Google Workspace CLI）のマルチアカウント運用規約。
# SKILL.md が references/auth-login.md を相対参照し、PreToolUse hook 本体は
# hooks/hook.js（依存バンドル済みの単一ファイル）。3ファイルとも同じ rev で揃える
# 必要があるため、その時点の repo HEAD で pin する（3ファイルそれぞれの
# 「最後にそのファイルを触ったcommit」は互いに異なる別々の値だが、HEAD の
# 時点でどれも取り込み済みなので内容としては最新）。
# 注意: agent-skills-outdated の scan_vendor_pins は「pin が各パスの最新
# 変更commitを祖先として含むか」を compare API で判定する（単純な文字列一致
# ではない）。これは1つの pin で複数ファイルを束ねる vendor（このskillのように
# 各ファイルの最終変更commitがpinと一致しない）に対応するため。
# hooks/hook.js・references/auth-login.md だけが更新されて SKILL.md に触れられない
# ケースも、vendor-extra-paths metadata（sync_repo_file が extra_files から自動生成）
# 経由で同じ scan_vendor_pins が検知する（dotfiles-private の nix/hosts/yosuke/common.nix）。
GWS_MULTI_ACCOUNT_REPO="devxoul/gws-multi-account"
GWS_MULTI_ACCOUNT_PATH="skills/gws-multi-account/SKILL.md"
GWS_MULTI_ACCOUNT_EXTRA="skills/gws-multi-account/references/auth-login.md:references/auth-login.md hooks/hook.js:hooks/hook.js"
GWS_MULTI_ACCOUNT_REV="1f8172789bc91e3f481c72f330d181b852205b05"

# latex-devkit: 自作だが、他の自作 skill のように personal-agent-skills には置かず
# ツール本体の repo（TMLlaboratory/latex-devkit）に同居させている（2026-08〜。
# 2026-09 に YosukeIida から TMLlaboratory org へ transfer）。
# skill がドキュメントする対象そのもの（Makefile・docker-compose 構成）と
# 同じ repo に置くことで、ツール側の変更と skill の記述が drift しにくくなる。
# upstream は他ユーザーも使える汎用形（$LATEX_DEVKIT_DIR 変数化・allowed-tools 無し）。
# ここでの局所パッチで allowed-tools と、他 skill との住み分け注記を足した
# description に差し替える。
LATEX_DEVKIT_REPO="TMLlaboratory/latex-devkit"
LATEX_DEVKIT_PATH="skills/latex-devkit/SKILL.md"
LATEX_DEVKIT_REV="a749683fd4f9fef7dffda772221463321849b720"

# nihongo: 日本語の文章を人が書く文に近づける skill（AnIT012/nihongo、MIT）。
# upstream は marketplace を配らず、skill 本体が repo 内の nihongo/ にあるため vendor する。
# SKILL.md が references/ と scripts/ を、ALWAYS.md（常駐用の Lite）とともに相対参照するので、
# nihongo/ のうち WEB.md（Web 版の設定欄用）と scripts/mcp_server.py（cli.py の mcp サブコマンドだけが読む）を除く 30 ファイルを同じ rev で取る。pin は repo の HEAD（複数ファイルを束ねるため。
# 理由は gws-multi-account と同じ）。ALWAYS.md は取り込むだけで、CLAUDE.md・AGENTS.md には
# 追記しない（常駐させるかは別の判断）。
NIHONGO_REPO="AnIT012/nihongo"
NIHONGO_PATH="nihongo/SKILL.md"
NIHONGO_EXTRA="nihongo/ALWAYS.md:ALWAYS.md nihongo/references/ai-patterns.md:references/ai-patterns.md nihongo/references/business-email.md:references/business-email.md nihongo/references/conversation.md:references/conversation.md nihongo/references/craft.md:references/craft.md nihongo/references/entry-sheet.md:references/entry-sheet.md nihongo/references/essays-and-promotion.md:references/essays-and-promotion.md nihongo/references/keigo.md:references/keigo.md nihongo/references/make-profile.md:references/make-profile.md nihongo/references/marketing-copy.md:references/marketing-copy.md nihongo/references/media.md:references/media.md nihongo/references/messaging.md:references/messaging.md nihongo/references/notices.md:references/notices.md nihongo/references/orthography.md:references/orthography.md nihongo/references/personal-profile.md:references/personal-profile.md nihongo/references/register.md:references/register.md nihongo/references/review.md:references/review.md nihongo/references/slides-and-documents.md:references/slides-and-documents.md nihongo/references/speech.md:references/speech.md nihongo/references/technical-writing.md:references/technical-writing.md nihongo/references/titles.md:references/titles.md nihongo/references/translation.md:references/translation.md nihongo/references/ui-copy.md:references/ui-copy.md nihongo/scripts/__init__.py:scripts/__init__.py nihongo/scripts/check_meaning.py:scripts/check_meaning.py nihongo/scripts/cli.py:scripts/cli.py nihongo/scripts/inbox.py:scripts/inbox.py nihongo/scripts/revert_broken.py:scripts/revert_broken.py nihongo/scripts/trim_commas.py:scripts/trim_commas.py"
NIHONGO_REV="290f2817fb50fd16d98aa7b3c9093a9119a92339"

# tsuzuri: 日本語の文章を、執筆意図と文機能を記録しながら一文ずつ書く skill（MaryCache/tsuzuri）。
# upstream は marketplace を配らず（plugin 定義が無い）、skill 本体が repo 内の skills/tsuzuri/ にあるため vendor する。
# SKILL.md が references/ と scripts/tsuzuri.py を相対参照するので、tests/ を除く全ファイルを同じ rev で取る。
# pin は repo の HEAD（複数ファイルを束ねるため。理由は gws-multi-account と同じ）。
# 閲覧アプリ（app/）は skill に含まれないので vendor せず、~/workspace/github.com/MaryCache/tsuzuri の clone から起動する。
# SKILL.md は同梱スクリプトを素の python3 で呼ぶため、tools/agent-switch/runtime-guards/python-guard.sh が uv に渡す。
TSUZURI_REPO="MaryCache/tsuzuri"
TSUZURI_PATH="skills/tsuzuri/SKILL.md"
TSUZURI_EXTRA="skills/tsuzuri/references/checklist.md:references/checklist.md skills/tsuzuri/references/cold-read.md:references/cold-read.md skills/tsuzuri/references/cold-reader-prompt.md:references/cold-reader-prompt.md skills/tsuzuri/references/intent-quality.md:references/intent-quality.md skills/tsuzuri/references/read-review.md:references/read-review.md skills/tsuzuri/references/requirements-and-design.md:references/requirements-and-design.md skills/tsuzuri/references/review-load.md:references/review-load.md skills/tsuzuri/references/revise.md:references/revise.md skills/tsuzuri/references/session-log-prompt.md:references/session-log-prompt.md skills/tsuzuri/references/tag-vocabulary.md:references/tag-vocabulary.md skills/tsuzuri/references/templates/README.md:references/templates/README.md skills/tsuzuri/references/templates/ブログとエッセイ.md:references/templates/ブログとエッセイ.md skills/tsuzuri/references/templates/仕事の報告と提案.md:references/templates/仕事の報告と提案.md skills/tsuzuri/references/templates/論文（LaTeX）.md:references/templates/論文（LaTeX）.md skills/tsuzuri/references/words.tsv:references/words.tsv skills/tsuzuri/scripts/tsuzuri.py:scripts/tsuzuri.py"
TSUZURI_REV="45662f33af171271f8889822a187d7758f8a6438"

# ux-interaction-review / ux-review（NickCrew/claude-cortex、MIT）: アプリの UX review の基準
# （状態の網羅・操作の作法・ユーザビリティのヒューリスティック・WCAG）。アプリの操作やコードの読みは
# 既存の道具に任せ、判定の基準だけをこの 2 つから借りる（2026-12-01 に Ararat の UX review の検討で採用）。
# REV は各ディレクトリを最後に変更した commit。
UX_INTERACTION_REVIEW_REPO="NickCrew/claude-cortex"
UX_INTERACTION_REVIEW_PATH="skills/ux-interaction-review/SKILL.md"
UX_INTERACTION_REVIEW_EXTRA="skills/ux-interaction-review/references/state-and-interaction-patterns.md:references/state-and-interaction-patterns.md"
UX_INTERACTION_REVIEW_REV="358d6f46872d44515594c4a306f8fe804b749aae"
UX_REVIEW_REPO="NickCrew/claude-cortex"
UX_REVIEW_PATH="skills/ux-review/SKILL.md"
UX_REVIEW_REV="04d19ce18f7847e9ede7ecd57cee85c6ab436ac7"

DEST="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/agents/skills"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

check_mode=0
if [ "${1:-}" = "--check" ]; then
  check_mode=1
fi

sync_one() {
  local name="$1" url="$2" rev="$3"
  local clone_dir="$WORK/$name"

  git clone -q "$url" "$clone_dir"

  if [ "$check_mode" -eq 1 ]; then
    local head
    head="$(git -C "$clone_dir" rev-parse HEAD)"
    if [ "$head" = "$rev" ]; then
      echo "$name: up to date (pinned $rev)"
    else
      local behind
      behind="$(git -C "$clone_dir" rev-list --count "$rev..$head" 2>/dev/null || echo "?")"
      echo "$name: $behind new commit(s) since pinned $rev (HEAD=$head)"
    fi
    return
  fi

  git -C "$clone_dir" checkout -q "$rev"
  # 変数が空でも rm -rf / にならないよう :? で防御する
  rm -rf "${DEST:?}/${name:?}"
  mkdir -p "$DEST/$name"
  cp "$clone_dir/SKILL.md" "$DEST/$name/SKILL.md"
  echo "synced $name @ $rev -> $DEST/$name/SKILL.md"
}

# repo 直下の1ファイルを vendor する。gist と違い、ローカルで意図的に持つ差分
# （allowed-tools と、必要な skill だけ description）をここでパッチとして再適用し、
# 更新検知用の vendor-* metadata を注入する。手で編集しないこと（次回 sync で上書きされる）。
# $5 = allowed-tools の値。省略・空文字なら付けない（Bash等のツール呼び出しを
# 持たない純粋な書式・文章規約 skill 向け）。$6 = description の上書き行
# （frontmatter の `description: ...` 1行そのもの）。省略時は description を上書きしない。
# $7 = 削除したい行の正規表現パターン（grep -E -v にそのまま渡す）。upstream の
# disable-model-invocation: true のような、自動発動を妨げるフラグを落とすときに使う。
# $8 = SKILL.md 以外に一緒に vendor したい追加ファイルの repo 相対パス（空白区切り、
# 複数可）。SKILL.md から相対参照される補助ファイル（*-FORMAT.md 等）を持つ skill 用。
# 各エントリは `repo相対パス` か `repo相対パス:vendor先相対パス`（コロン区切り）。
# コロン省略時は vendor 先は basename 直下（従来通り、ADR-FORMAT.md 等サブディレクトリを
# 持たない skill 向け）。コロンありは vendor 先にサブディレクトリを再現する
# （gws-multi-account の references/・hooks/ のように、skill 内の相対参照や
# hook 内に埋め込まれたパス文字列がそのまま通るようにするため）。
sync_repo_file() {
  local name="$1" repo="$2" path="$3" rev="$4" allowed_tools="${5:-}" desc_override="${6:-}" \
    strip_pattern="${7:-}" extra_files="${8:-}"
  local dest="$DEST/$name/SKILL.md"

  if [ "$check_mode" -eq 1 ]; then
    # 更新確認は agent-skills-outdated が vendor-* を読んで行うのでそちらに委ねる。
    # ここで二重にAPIを叩かない。
    echo "$name: pinned $rev (更新確認は agent-skills-outdated が行う)"
    return
  fi

  local raw="$WORK/$name.md"
  gh api "repos/$repo/contents/$path?ref=$rev" \
    -H "Accept: application/vnd.github.raw" >"$raw"

  # --- ローカルパッチ1: allowed-tools を足す（upstream には無い） -------------
  # 権限プロンプトを最小限にするため。frontmatter の閉じ `---` の直前に挿入する。
  if [ -n "$allowed_tools" ] && ! grep -q '^allowed-tools:' "$raw"; then
    awk -v tools="$allowed_tools" '
      NR == 1 && $0 == "---" { print; infm = 1; next }
      infm && $0 == "---" {
        print "allowed-tools: " tools
        print
        infm = 0
        next
      }
      { print }
    ' "$raw" >"$raw.patched" && mv "$raw.patched" "$raw"
  fi

  # --- ローカルパッチ2: description を差し戻す（指定した skill のみ） ---------
  # upstream が発動条件を絞った skill でも、ここでは自動発動する挙動を維持する（自作 skill
  # 全体の方針。disable-model-invocation を使わず発動を保つ、という判断に揃える）。
  if [ -n "$desc_override" ]; then
    if ! grep -q '^description: ' "$raw"; then
      echo "sync: $name の frontmatter に description 行が見つからない（upstream の形式が変わった？）" >&2
      exit 1
    fi
    awk -v repl="$desc_override" '
      !done_desc && /^description: / { print repl; done_desc = 1; next }
      { print }
    ' "$raw" >"$raw.patched" && mv "$raw.patched" "$raw"
  fi

  # --- ローカルパッチ3: 指定パターンに一致する行を削除 -----------------------
  # 例: grill-with-docs の `disable-model-invocation: true` を落として、
  # 自作 skill 全体の方針（自動発動を維持する）に揃える。
  if [ -n "$strip_pattern" ]; then
    grep -v -E "$strip_pattern" "$raw" >"$raw.patched" && mv "$raw.patched" "$raw"
  fi

  # extra_files の src 部分（repo相対パス）だけを空白区切りで集める。
  # vendor-extra-paths metadata に使う（agent-skills-outdated が SKILL.md 以外の
  # vendor 済みファイルの更新も検知できるようにするため）。
  local extra_srcs="" f_probe
  for f_probe in $extra_files; do
    case "$f_probe" in
      *:*) extra_srcs="$extra_srcs ${f_probe%%:*}" ;;
      *) extra_srcs="$extra_srcs $f_probe" ;;
    esac
  done
  extra_srcs="${extra_srcs# }"

  # --- vendor-* metadata を注入（agent-skills-outdated が読む） --------------
  # github-* にしないのは、gh skill がリポジトリルートの tree を見て
  # upstream の全 commit を「更新あり」と誤検知するのを避けるため。
  # vendor-extra-paths は extra_files の src を同じ vendor-commit 基準で
  # 追加チェックできるようにするための拡張（scan_vendor_pins 側で読む）。
  # upstream が metadata: を持つとき（version など）に2つ目の metadata:
  # を足すと YAML のキー重複になるので、既存の metadata: の中へ同じ字下げで足す。
  awk -v repo="$repo" -v path="$path" -v rev="$rev" -v extra="$extra_srcs" '
    function vendor(ind) {
      print ind "vendor-repo: " repo
      print ind "vendor-path: " path
      print ind "vendor-commit: " rev
      if (extra != "") print ind "vendor-extra-paths: " extra
    }
    NR == 1 && $0 == "---" { print; infm = 1; next }
    pending {
      pending = 0
      if (match($0, /^ +/)) vendor(substr($0, 1, RLENGTH)); else vendor("    ")
    }
    infm && /^metadata:[ \t]*$/ { print; pending = 1; has_meta = 1; next }
    infm && $0 == "---" {
      if (!has_meta) { print "metadata:"; vendor("    ") }
      print
      infm = 0
      next
    }
    { print }
  ' "$raw" >"$raw.patched" && mv "$raw.patched" "$raw"

  # extra_files: SKILL.md が相対参照する補助ファイルを同じ rev から取得しておく。
  # `src:dest` 形式ならサブディレクトリ構造を vendor 先に再現し、`src` 単独なら
  # 従来通り basename 直下に置く。
  local -a extra_dests=()
  local f src dest_rel safe_name
  for f in $extra_files; do
    case "$f" in
      *:*)
        src="${f%%:*}"
        dest_rel="${f#*:}"
        ;;
      *)
        src="$f"
        dest_rel="$(basename "$f")"
        ;;
    esac
    # $WORK 側の一時保存先はパスのまま使うとサブディレクトリ衝突するため、
    # / を _ に潰した安全な一時ファイル名にする。
    safe_name="$(printf '%s' "$dest_rel" | tr '/' '_')"
    gh api "repos/$repo/contents/$src?ref=$rev" \
      -H "Accept: application/vnd.github.raw" >"$WORK/$name-$safe_name"
    extra_dests+=("$dest_rel")
  done

  # 変数が空でも rm -rf / にならないよう :? で防御する
  rm -rf "${DEST:?}/${name:?}"
  mkdir -p "$DEST/$name"
  cp "$raw" "$dest"
  for dest_rel in "${extra_dests[@]+"${extra_dests[@]}"}"; do
    safe_name="$(printf '%s' "$dest_rel" | tr '/' '_')"
    mkdir -p "$DEST/$name/$(dirname "$dest_rel")"
    cp "$WORK/$name-$safe_name" "$DEST/$name/$dest_rel"
  done
  echo "synced $name @ $rev -> $dest"
}

sync_one "cognitive-rhythm-writing" "$GIST_COGNITIVE_RHYTHM" "$REV_COGNITIVE_RHYTHM"
sync_one "japanese-tech-writing" "$GIST_JAPANESE_TECH_WRITING" "$REV_JAPANESE_TECH_WRITING"
sync_repo_file "writing-quotation" "$WRITING_QUOTATION_REPO" "$WRITING_QUOTATION_PATH" "$WRITING_QUOTATION_REV"
sync_repo_file "grilling" "$GRILLING_REPO" "$GRILLING_PATH" "$GRILLING_REV"
sync_repo_file "domain-modeling" "$DOMAIN_MODELING_REPO" "$DOMAIN_MODELING_PATH" "$DOMAIN_MODELING_REV" \
  "" "" "" "$DOMAIN_MODELING_EXTRA"
sync_repo_file "grill-with-docs" "$GRILL_WITH_DOCS_REPO" "$GRILL_WITH_DOCS_PATH" "$GRILL_WITH_DOCS_REV" \
  "" "" '^disable-model-invocation:'
sync_repo_file "gws-multi-account" "$GWS_MULTI_ACCOUNT_REPO" "$GWS_MULTI_ACCOUNT_PATH" "$GWS_MULTI_ACCOUNT_REV" \
  "" "" "" "$GWS_MULTI_ACCOUNT_EXTRA"
sync_repo_file "latex-devkit" "$LATEX_DEVKIT_REPO" "$LATEX_DEVKIT_PATH" "$LATEX_DEVKIT_REV" \
  "Bash(make:*), Bash(docker:*)" \
  'description: latex-devkit を使って LaTeX を Docker でビルドする操作スキル。「PDFをビルドして」「latexでコンパイルして」「ビルドして」などの表現がトリガー。外部リポジトリの papers/ 以下のプロジェクトのビルドにも対応。※既存 LaTeX プロジェクトのビルド専用。サーベイ論文の執筆工程一式（文献収集〜章ドラフト〜PDF 化）は tmllab-academic-survey-paper が担当。'
sync_repo_file "nihongo" "$NIHONGO_REPO" "$NIHONGO_PATH" "$NIHONGO_REV" \
  "" "" "" "$NIHONGO_EXTRA"
sync_repo_file "tsuzuri" "$TSUZURI_REPO" "$TSUZURI_PATH" "$TSUZURI_REV" \
  "" "" "" "$TSUZURI_EXTRA"
sync_repo_file "ux-interaction-review" "$UX_INTERACTION_REVIEW_REPO" "$UX_INTERACTION_REVIEW_PATH" \
  "$UX_INTERACTION_REVIEW_REV" "" "" "" "$UX_INTERACTION_REVIEW_EXTRA"
sync_repo_file "ux-review" "$UX_REVIEW_REPO" "$UX_REVIEW_PATH" "$UX_REVIEW_REV"
# ローカルパッチ: upstream の SKILL.md は accounts.json のマージに裸の `node -e` を
# 使い、「Claude Code や opencode を動かすマシンには必ず node がある」という前提で
# 書かれている。この環境には no-language-runtime-in-base-env により裸の node が PATH に無いため、
# nix pin 済みの node を指す $GWS_MULTI_ACCOUNT_NODE（nix/home/packages.nix）
# 経由に差し替える。sync_repo_file の汎用パッチ機構（frontmatter 差し替え前提）では
# 表現しづらい複数行置換なので、専用関数として最後に適用する。
# 対象は bash/zsh の行継続（`\` の直後）に続く `node -e "` の2箇所のみ
# （PowerShell 例のブロックは `$env:` 変数参照の作法が異なるため触らない）。
patch_gws_multi_account_node_path() {
  local f="$DEST/gws-multi-account/SKILL.md"
  [ -f "$f" ] || return 0
  perl -0777 -pi -e '
    s/\\\n(\s*)node -e "/\\\n$1"\$GWS_MULTI_ACCOUNT_NODE" -e "/g;
    s/Use Node for cross-platform JSON merging — no `jq` dependency\. Node is guaranteed present on any machine running Claude Code or opencode\./Use "\$GWS_MULTI_ACCOUNT_NODE" (a nix-pinned Node.js binary) for cross-platform JSON merging — no `jq` dependency. There is no bare `node` on PATH in this environment by design; see the dotfiles no-language-runtime-in-base-env policy./g;
  ' "$f"
}
# ローカルパッチ: ux-interaction-review は自分の references を upstream の repo 相対パス
# （skills/ux-interaction-review/references/...）で書いている。vendor 先では skill 直下の references/ になる。
patch_ux_interaction_review_path() {
  local f="$DEST/ux-interaction-review/SKILL.md"
  [ -f "$f" ] || return 0
  perl -pi -e 's#`skills/ux-interaction-review/references/#`references/#g' "$f"
}
# 固定文字列の全置換。上の 2 つと違い、対象が無ければ止める（upstream が変わってパッチが外れたのを黙って通さない）。
patch_replace() {
  local skill="$1" relfile="$2" old="$3" new="$4"
  local f="$DEST/$skill/$relfile"
  if ! OLD="$old" perl -0777 -ne 'exit(index($_, $ENV{OLD}) < 0)' "$f"; then
    echo "sync: [$skill] patch target not found in $relfile: $old" >&2
    exit 1
  fi
  OLD="$old" NEW="$new" perl -0777 -pi -e 's/\Q$ENV{OLD}\E/$ENV{NEW}/g' "$f"
}
# 行頭が prefix の行を消す。ちょうど 1 行でなければ止める。
patch_delete_line() {
  local skill="$1" relfile="$2" prefix="$3"
  local f="$DEST/$skill/$relfile" n
  n=$(PRE="$prefix" perl -ne '$n++ if index($_, $ENV{PRE}) == 0; END { print $n + 0 }' "$f")
  if [ "$n" != 1 ]; then
    echo "sync: [$skill] $relfile has $n lines starting with: $prefix (expected 1)" >&2
    exit 1
  fi
  PRE="$prefix" perl -ni -e 'print unless index($_, $ENV{PRE}) == 0' "$f"
}
patch_text_fixes() {
  # 例外は 4 つ、拍の点検は手順4 なのに、本文の参照が古い番号のまま。
  patch_replace cognitive-rhythm-writing SKILL.md "例外1〜3のどれかの形に収まらない限り" "例外1〜4のどれかの形に収まらない限り"
  patch_replace cognitive-rhythm-writing SKILL.md "文書側は、例外3形に該当しない限り" "文書側は、例外1〜4の形に該当しない限り"
  patch_replace cognitive-rhythm-writing SKILL.md "文の拍がない。点検手順3を適用する。" "文の拍がない。点検手順4を適用する。"
  # 良い例の「本章では〜を扱う」は、同じ節が使わない表現に挙げた形である。
  patch_replace japanese-tech-writing SKILL.md "悪い例：「本章では、〇〇の理論を正面から扱う」「この前提を" "悪い例：「この前提を"
  patch_replace japanese-tech-writing SKILL.md "良い例：「本章では、〇〇の理論を扱う」「ここで" "良い例：「ここで"
  # design-journey-review は vendor していない。
  patch_replace ux-review SKILL.md ' (use `design-journey-review`)' ""
  patch_replace ux-interaction-review SKILL.md ' Use `design-journey-review` for those.' ""
  # 文の数の上限は、読み手に必要な前提や確認まで削らせる。
  patch_replace nihongo SKILL.md "成果物の外に添える補足は1〜2文まで。" \
    "成果物の外に添える補足は、前提や確認したい点など、読み手が成果物を使うのに必要なことだけにする。"
  # 表現の学習はその場で profile.md に書かせない。会話の記録から style-digest が拾う（experience の capture-via-transcript）。
  patch_delete_line nihongo SKILL.md "- **透明な1行学習（黙って書かない）**："
  patch_replace nihongo SKILL.md "自分の文を貼って「私の書き方を覚えて」と頼まれた時にも使う。" ""
  patch_replace nihongo SKILL.md "- 書き方メモの作成・プリセット・透明な1行学習 →" "- 書き方メモの作成・プリセット →"
  # 呼び出し元として名指す survey・ja-explainer は、この環境に無い。
  patch_replace writing-quotation SKILL.md " Other sourced-writing skills (survey, ja-explainer, ...) reference this skill." ""
  patch_replace writing-quotation SKILL.md ' Other skills that produce sourced deliverables (`survey`, `ja-explainer`, and similar) reference this one.' ""
  patch_replace writing-quotation SKILL.md $'\n\n- `survey`: Assertion-Evidence ordering — state the claim in prose first, then back it up with a quotation. The `label` slot holds the publication or source name.\n- `ja-explainer` (detailed paper explainers): References to the paper under review omit the author and use position only (`[p.X, Section Y.Z]`). References to other works use `[author-short (YYYY/MM)]`.' ""
}
# md の句読点を「，」「．」にそろえる（user の表記）。上のパッチのアンカーは upstream の「、」「。」なので最後に当てる。
# プログラムの言語を付けたコードの塊と `…`、同じ行で両方の記号を対比して挙げる括弧（「、。」と「，．」など）は変えない。
# 言語の無い塊や markdown・latex の塊は例文なので変える。dotfiles-private の sync-lab-skills.sh にも同じ関数がある。
ja_punct() {
  perl -CSD -Mutf8 -0777 -pi -e '
    my @k;
    my $keep = sub { push @k, $_[0]; "\x{E000}" . $#k . "\x{E001}" };
    my $code = qr/^`*(?:bash|sh|zsh|console|shell|js|javascript|ts|typescript|python|py|perl|ruby|go|rust|json|jsonc|yaml|yml|toml|nix|sql|regex|diff|applescript|swift)\b/i;
    s/(^[ \t]*```([^\n]*)\n.*?^[ \t]*```)/ my ($b, $t) = ($1, $2); $t =~ $code ? $keep->($b) : $b /gmse;
    s/(`[^`\n]+`)/$keep->($1)/ge;
    s{^.*$}{
      my $l = $&;
      $l =~ s/([「『（][、。，．]+[」』）])/$keep->($1)/ge
        if $l =~ /[「『（][、。]+[」』）]/ && $l =~ /[「『（][，．]+[」』）]/;
      $l
    }gme;
    tr/、。/，．/;
    s/\x{E000}(\d+)\x{E001}/$k[$1]/g;
  ' "$@"
}
punct_japanese_skills() {
  local d f
  for d in cognitive-rhythm-writing japanese-tech-writing latex-devkit nihongo tsuzuri; do
    while IFS= read -r -d '' f; do ja_punct "$f"; done < <(find "$DEST/$d" -name '*.md' -not -path '*/scripts/*' -print0)
  done
}
if [ "$check_mode" -eq 0 ]; then
  patch_gws_multi_account_node_path
  patch_ux_interaction_review_path
  patch_text_fixes
  punct_japanese_skills
fi

# /// script
# requires-python = ">=3.11"
# ///
"""作業中の場面から、experience の判断の記録と knowledge の概念ノートを引いて agent の文脈に差し込む hook（Claude Code・Codex・opencode 共通）。

experience は、レコードの when-words（user の発言の語）・when-paths（書き込んだファイルのパスの glob）・when-commands（コマンドとツールの名前の先頭）に一致したものを 1 回に 1 件差し込む。
knowledge は語の重なりで探し、題とパスだけを差し込む。UserPromptSubmit は user の発言、PostToolUseFailure はパス・コマンド・エラーの行から探す。成功した道具では探さない。
user 以外から届いた発言（ほかのセッションの連絡・作業の完了の通知・要約からの再開文など）では、どちらも差し込まない。
どちらも、同じセッションで差し込んだものは繰り返さない。SessionStart（compact）でその記録を消し、要約で落ちたものをまた差し込めるようにする。
agent に「探すかどうか」を判断させると探さない（knowledge の agent-index-always-loaded.md）ので、毎回こちらで探す。
"""

import fnmatch
import hashlib
import json
import math
import os
import re
import subprocess
import sys
import time
from pathlib import Path

KNOWLEDGE = Path(os.environ.get("KNOWLEDGE_DIR", Path.home() / "workspace/github.com/YosukeIida/knowledge"))
# Codex の共有の app-server は login shell の環境変数を持たずに hook を起こすので，KNOWLEDGE_DIR と同じく既定の置き場を持つ．
EXPERIENCE = os.environ.get("EXPERIENCE_DIR", str(Path.home() / "workspace/github.com/YosukeIida/dotfiles-private/experience"))
MANIFEST = os.environ.get("EXPERIENCE_MANIFEST", str(Path(EXPERIENCE) / "manifest.tsv"))
STATE = Path(os.environ.get("KNOWLEDGE_RECALL_STATE", Path.home() / ".local/state/knowledge-recall"))
# Codex は約 2,500 トークンを超える hook の出力をファイルに逃がすので、日本語 1 文字 ≒ 1 トークンとして下回らせる。
# experience と knowledge で 1 つの枠を分け、experience を先に入れる。
BUDGET = 2000
TOP = 2
MIN_SCORE = 2.5
FAILURE_MIN_SCORE = 16
QUERY_MAX = 4000

TERM = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.\-]{2,}|[ァ-ヴー]{3,}|[一-龥々]{2,}")
# 1 位の何割までを差し込むか。似た題のノートが同点で並ぶと、関係の薄いものまで入る。
RELATIVE = 0.6
ERROR_LINE = re.compile(r"error|exception|traceback|failed|denied|not found|unavailable|エラー|失敗", re.I)
# どのパスにも出る置き場（ホーム、github の owner、herdr の worktree、セッションの scratchpad）で当てない。
PATH_NOISE = [
    (re.compile(r"~/workspace/github\.com/[^/\s]+(?=/|\s|$)"), ""),
    (re.compile(r"~/herdr/workspaces/([^/\s]+)(?:/[^/\s]+)?(?=/|\s|$)"), r"/\1"),
    (re.compile(r"/(?:private/)?(?:tmp|var/folders)/\S*?/scratchpad(?=/|\s|$)"), ""),
    (re.compile(r"~/\.(?:claude|codex[^/\s]*)(?=/|\s|$)"), ""),
]
# 道具の入力に必ず出るコマンド名・英語の機能語・ディレクトリやファイルの汎用の名前。どのノートの題にも出うるので、道具の場面では数えない。
TOOL_STOP = frozenset("""
git grep rg ls cat sed awk head tail find echo printf cd cp mv rm mkdir touch chmod bash zsh sh python python3 uv run npm npx
node jq curl wc sort uniq xargs diff status log show add commit push pull clone fetch branch checkout test true false null
json the and not for with from list open dict print import def return then done while else exit set get new file files dir
tmp var users yosuke private usr bin lib local share state default config app apps main work repo docs doc code build site
settings plugin plugins project projects workspace workspaces src scripts tests notes txt yaml yml toml out results cache data
claude codex agent agents github.com
""".split())
DATE_LIKE = re.compile(r"\d[\d-]*")
PATH_KEYS = ("file_path", "path", "notebook_path", "url")
WRITE_TOOLS = ("Edit", "Write", "NotebookEdit", "apply_patch")
PATCH_FILE = re.compile(r"^\*\*\* (?:Add|Update|Delete) File: (.+)$", re.M)
NOT_USER = re.compile(r"\s*(?:<(?:pasted_content|system-reminder)[^>]*>\s*)?(?:<hc[ >]|<task-notification>|<agent-message|\[SYSTEM NOTIFICATION"
                      r"|Another Claude session sent a message|This session is being continued from a previous|Base directory for this skill:)")
SHELL_SPLIT = re.compile(r"&&|\|\||[;|\n]")
ENV_ASSIGN = re.compile(r"^(?:[A-Za-z_][A-Za-z0-9_]*=\S*\s+)+")
FIELD = re.compile(r"^\*\*(判断|Why|前提|確度)\*\*")
EXP_HEADER = ("経験知（過去に user が下した判断）から、いまの場面に当てはまりそうな記録を自動で差し込んだ。"
              "前提が今も成り立つなら判断に従う。前提が外れていたら、従う前に user に伝え、返答に「前提が外れた: {name}」と 1 行で書く。"
              "場面が違えば無視してよい。")


def frontmatter(text):
    m = re.match(r"---\n(.*?)\n---\n", text, re.S)
    if not m:
        return {}, text
    fields = {}
    for line in m.group(1).splitlines():
        k, sep, v = line.partition(":")
        if sep and not line.startswith(" "):
            fields[k.strip()] = v.strip().strip("'\"")
    return fields, text[m.end():]


def load_notes():
    notes = []
    for path in sorted(KNOWLEDGE.glob("[a-z]*.md")):
        fields, _ = frontmatter(path.read_text())
        if fields.get("type") != "Concept" or fields.get("status") == "deprecated":
            continue
        keys = " ".join([fields.get("title", ""), fields.get("description", ""), fields.get("aliases", ""),
                         path.stem.replace("-", " ")])
        terms = {t.lower() for t in TERM.findall(keys)}
        notes.append({"slug": path.stem, "path": str(path), "title": fields.get("title", path.stem), "terms": terms})
    return notes


def event_paths(event):
    tool_input = event.get("tool_input") or {}
    if not isinstance(tool_input, dict):
        return []
    cwd = event.get("cwd") or os.getcwd()
    paths = [str(tool_input[k]) for k in PATH_KEYS if tool_input.get(k)]
    if event.get("tool_name") == "apply_patch":
        paths += PATCH_FILE.findall(str(tool_input.get("command", "")))
    home = str(Path.home())
    out = []
    for p in paths:
        p = p.replace("~", home, 1) if p.startswith("~") else p
        p = p if p.startswith(("/", "http")) else os.path.normpath(os.path.join(cwd, p))
        out.append(p.replace(home, "~", 1))
    return out


def command_segments(event):
    command = str((event.get("tool_input") or {}).get("command", "")) if isinstance(event.get("tool_input"), dict) else ""
    return [ENV_ASSIGN.sub("", s.strip()) for s in SHELL_SPLIT.split(command) if s.strip()]


def query_text(event):
    name = event.get("hook_event_name", "")
    if name == "UserPromptSubmit":
        return event.get("prompt", "")
    if name != "PostToolUseFailure":
        return ""
    errors = [l for l in str(event.get("error", "")).splitlines() if ERROR_LINE.search(l)][:20]
    return "\n".join(event_paths(event) + command_segments(event) + errors)


def rank(notes, query, stop=frozenset(), min_score=MIN_SCORE):
    q = query.replace(str(Path.home()), "~")
    for pattern, repl in PATH_NOISE:
        q = pattern.sub(repl, q)
    q = q.lower()[:QUERY_MAX]
    df = {}
    for n in notes:
        for t in n["terms"]:
            df[t] = df.get(t, 0) + 1
    scored = []
    for n in notes:
        hits = [t for t in n["terms"] if t not in stop and not (stop and DATE_LIKE.fullmatch(t)) and contains(q, t)]
        score = sum(math.log(len(notes) / df[t]) for t in hits)
        if score >= min_score and len(hits) >= 2:
            scored.append((score, n, hits))
    scored.sort(key=lambda s: -s[0])
    return [s for s in scored[:TOP] if s[0] >= scored[0][0] * RELATIVE]


def contains(q, term):
    # 英数字の語は前後が英数字でないときだけ当てる（compose の中の omp を拾わない）。日本語は語の境目が無いので部分一致。
    if term.isascii():
        return re.search(rf"(?<![a-z0-9]){re.escape(term)}(?![a-z0-9])", q) is not None
    return term in q


def render(picked, budget=BUDGET):
    out, slugs, used = [], [], 0
    for _, n, _ in picked:
        block = f"- {n['title']}（{n['path']}）"
        if used + len(block) > budget:
            break
        out.append(block)
        slugs.append(n["slug"])
        used += len(block)
    if not out:
        return "", []
    return ("knowledge（repo をまたぐ理解のノート）の題から、語が重なるものを自動で並べた。"
            "題が今の作業の対象と一致するときだけ本文を読む。\n" + "\n".join(out)), slugs


def repo_root(cwd):
    # worktree でも本体の repo の名前で scope を引く（worktree のディレクトリ名は作業の単位の名前）。
    r = subprocess.run(["git", "-C", cwd, "rev-parse", "--path-format=absolute", "--git-common-dir"],
                       capture_output=True, text=True)
    common = Path(r.stdout.strip()) if r.returncode == 0 else None
    return str(common.parent) if common and common.name == ".git" else cwd


def scopes(cwd):
    """experience-inject.sh と同じく、global・その repo の短名・GROUPS.md で結んだ相手のディレクトリを返す。"""
    root = repo_root(cwd)
    short, best = Path(root).name, 0
    if MANIFEST and Path(MANIFEST).is_file():
        for line in Path(MANIFEST).read_text().splitlines():
            p, _, s = line.partition("\t")
            if s.strip() and p + "/" in root + "/" and len(p) > best:
                short, best = s.strip(), len(p)
    dirs = {"global", short}
    groups = Path(EXPERIENCE) / "GROUPS.md"
    if groups.is_file():
        for line in re.sub(r"<!--.*?-->", "", groups.read_text(), flags=re.S).splitlines():
            if not line.strip() or re.match(r"\s*(#|```)", line):
                continue
            members = {m.strip() for m in line.split(",")}
            if short in members:
                dirs |= members
    return dirs


def split_list(value):
    return [w.strip() for w in value.split(",") if w.strip()]


def load_records(dirs):
    records = []
    for d in sorted(dirs):
        for path in sorted((Path(EXPERIENCE) / d).glob("*.md")):
            fields, body = frontmatter(path.read_text())
            when = {k: split_list(fields.get(f"when-{k}", "")) for k in ("words", "paths", "commands")}
            if not any(when.values()):
                continue
            parts, cur = {}, None
            for line in body.splitlines():
                m = FIELD.match(line)
                if m:
                    cur = m.group(1)
                    parts[cur] = [line]
                elif cur and line.strip() and not line.startswith("関連:"):
                    parts[cur].append(line)
                else:
                    cur = None
            records.append({"name": path.stem, "path": str(path), "parts": {k: "\n".join(v) for k, v in parts.items()}, **when})
    return records


def record_hits(r, event):
    name = event.get("hook_event_name", "")
    if name == "UserPromptSubmit":
        q = event.get("prompt", "").lower()
        return [("words", w) for w in r["words"] if contains(q, w.lower())]
    hits = []
    paths = event_paths(event) if event.get("tool_name") in WRITE_TOOLS else []
    home = str(Path.home())
    for g in r["paths"]:
        if any(fnmatch.fnmatchcase(p, g) or fnmatch.fnmatchcase(p.replace("~", home, 1), g) for p in paths):
            hits.append(("paths", g))
    segments, tool = command_segments(event), str(event.get("tool_name") or "")
    for c in r["commands"]:
        if tool.startswith(c) or any(s == c or s.startswith(c + " ") for s in segments):
            hits.append(("commands", c))
    return hits


def pick_record(records, event, seen):
    """一致した語・glob・コマンドが、ほかのレコードに少ないものほど重く数え、最も重いレコードを 1 件選ぶ。"""
    df = {}
    for r in records:
        for kind in ("words", "paths", "commands"):
            for v in r[kind]:
                df[(kind, v)] = df.get((kind, v), 0) + 1
    scored = []
    for r in records:
        hits = record_hits(r, event)
        if hits:
            scored.append((sum(math.log(1 + len(records) / df[h]) for h in hits), r, hits))
    scored.sort(key=lambda s: (-s[0], s[1]["name"]))
    picked = next((s for s in scored if "exp:" + s[1]["name"] not in seen), None)
    return scored, picked


def render_record(r, budget):
    """判断・前提・確度は全文を入れ、枠に入らないときは Why だけを切り詰める（本文のパスを添える）。"""
    p = r["parts"]
    head = EXP_HEADER.format(name=r["name"])
    fixed = [f"- {r['name']}", p.get("判断", ""), p.get("前提", ""), p.get("確度", ""), f"本文: {r['path']}"]
    room = budget - len(head) - sum(len(x) + 1 for x in fixed) - 1
    why = p.get("Why", "")
    if len(why) > room:
        why = why[:max(room - 1, 0)] + "…" if room > 20 else ""
    lines = fixed[:2] + ([why] if why else []) + fixed[2:]
    return head + "\n" + "\n".join(l for l in lines if l)


def main():
    event = json.load(sys.stdin)
    name = event.get("hook_event_name", "")
    session = re.sub(r"[^A-Za-z0-9_-]", "", str(event.get("session_id", "unknown"))) or "unknown"
    seen_file = STATE / "sessions" / f"{session}.json"
    if name == "SessionStart":
        seen_file.unlink(missing_ok=True)
        return
    if name == "UserPromptSubmit" and NOT_USER.match(event.get("prompt", "")):
        return
    seen = set(json.loads(seen_file.read_text())) if seen_file.exists() else set()

    exp_scored, exp_picked, exp_context = [], None, ""
    if EXPERIENCE and Path(EXPERIENCE).is_dir():
        exp_scored, exp_picked = pick_record(load_records(scopes(event.get("cwd") or os.getcwd())), event, seen)
        if exp_picked:
            exp_context = render_record(exp_picked[1], BUDGET)

    query = query_text(event)
    limits = {} if name == "UserPromptSubmit" else {"stop": TOOL_STOP, "min_score": FAILURE_MIN_SCORE}
    candidates = rank(load_notes(), query, **limits) if query.strip() else []
    picked = [c for c in candidates if c[1]["slug"] not in seen]
    kn_context, injected = render(picked, BUDGET - len(exp_context))

    STATE.mkdir(parents=True, exist_ok=True)
    with open(STATE / "log.jsonl", "a") as log:
        log.write(json.dumps({"ts": int(time.time()), "event": name, "session": session, "tool": event.get("tool_name"),
                              "query": hashlib.sha256(query.encode()).hexdigest()[:12],
                              "candidates": [[c[1]["slug"], round(c[0], 2), sorted(c[2])] for c in candidates],
                              "injected": injected,
                              "experience": {"candidates": [[s[1]["name"], round(s[0], 2), [v for _, v in s[2]]] for s in exp_scored],
                                             "injected": [exp_picked[1]["name"]] if exp_picked else []}},
                             ensure_ascii=False) + "\n")
    context = "\n\n".join(c for c in (exp_context, kn_context) if c)
    if not context:
        return
    seen |= set(injected) | ({"exp:" + exp_picked[1]["name"]} if exp_picked else set())
    seen_file.parent.mkdir(parents=True, exist_ok=True)
    seen_file.write_text(json.dumps(sorted(seen)))
    print(json.dumps({"hookSpecificOutput": {"hookEventName": name, "additionalContext": context}}, ensure_ascii=False))


if __name__ == "__main__":
    main()

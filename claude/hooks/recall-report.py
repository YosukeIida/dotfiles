# /// script
# requires-python = ">=3.11"
# ///
"""knowledge-recall.py の記録（log.jsonl）から，経験知の差し込みを数え，判定用の標本を書き出す．

  uv run --script recall-report.py --since 2026-12-08 [--sample 60 --out sample.jsonl] [--misses 40 --misses-out misses.jsonl]

標本の各行には，差し込んだレコードと一致した語・glob・コマンドに，Claude Code の transcript から引いた契機
（発言の文か道具の入力）を添える．Codex・opencode のセッションは transcript の場所が違うので，契機は空になる．
当たり漏れの標本は，経験知を差し込まなかった発言から引く（記録は当たった場面しか残さないため）．
"""
import argparse
import collections
import datetime as dt
import glob
import hashlib
import json
import os
import random
from pathlib import Path

STATE = Path(os.environ.get("KNOWLEDGE_RECALL_STATE", Path.home() / ".local/state/knowledge-recall"))


def transcript_events(session):
    files = glob.glob(os.path.expanduser(f"~/.claude/projects/*/{session}.jsonl"))
    out = []
    for f in files:
        for line in open(f, errors="ignore"):
            try:
                o = json.loads(line)
                ts = dt.datetime.fromisoformat(o["timestamp"].replace("Z", "+00:00")).timestamp()
            except (json.JSONDecodeError, KeyError, ValueError):
                continue
            c = (o.get("message") or {}).get("content")
            if o.get("type") == "user" and isinstance(c, str):
                out.append((ts, "prompt", c))
            elif o.get("type") == "user" and isinstance(c, list) and any(x.get("type") == "text" for x in c if isinstance(x, dict)):
                out.append((ts, "prompt", "\n".join(x.get("text", "") for x in c if isinstance(x, dict) and x.get("type") == "text")))
            elif o.get("type") == "assistant" and isinstance(c, list):
                out += [(ts, "tool", json.dumps({"tool": x.get("name"), "input": x.get("input")}, ensure_ascii=False))
                        for x in c if isinstance(x, dict) and x.get("type") == "tool_use"]
    return sorted(out)


def trigger(events, ts, kind):
    # hook は発言の直後・道具の実行の直後に走るので，その時刻より前で最も近いものを契機とみなす．
    before = [e for e in events if e[1] == kind and e[0] <= ts + 1]
    return before[-1][2][:1500] if before else ""


def prompt_of(events, query):
    return next((e[2][:1500] for e in events if e[1] == "prompt"
                 and any(hashlib.sha256(t.encode()).hexdigest()[:12] == query for t in (e[2], e[2].strip()))), "")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--since", required=True, help="YYYY-MM-DD（この日の 0 時以降の記録を数える）")
    ap.add_argument("--sample", type=int, default=0)
    ap.add_argument("--out")
    ap.add_argument("--misses", type=int, default=0)
    ap.add_argument("--misses-out")
    a = ap.parse_args()
    since = dt.datetime.fromisoformat(a.since).timestamp()
    rows = [json.loads(l) for l in open(STATE / "log.jsonl") if l.strip()]
    rows = [r for r in rows if r["ts"] >= since]
    events = collections.Counter(r["event"] for r in rows)
    exp = [r for r in rows if (r.get("experience") or {}).get("injected")]
    by_record = collections.Counter(n for r in exp for n in r["experience"]["injected"])
    by_event = collections.Counter(r["event"] for r in exp)
    kn = collections.Counter(r["event"] for r in rows if r.get("injected"))
    print(f"記録 {len(rows)} 件（{dict(events)}）")
    print(f"経験知の差し込み {len(exp)} 回（{dict(by_event)}），レコード {len(by_record)} 件")
    for name, n in by_record.most_common():
        print(f"  {n:4d} {name}")
    print(f"knowledge の差し込み {sum(kn.values())} 回（{dict(kn)}）")
    if a.sample and a.out:
        cache = {}
        with open(a.out, "w") as w:
            for r in random.Random(0).sample(exp, min(a.sample, len(exp))):
                ev = cache.setdefault(r["session"], transcript_events(r["session"]))
                text = prompt_of(ev, r["query"]) if r["event"] == "UserPromptSubmit" else trigger(ev, r["ts"], "tool")
                hits = next((c[2] for c in r["experience"]["candidates"] if c[0] == r["experience"]["injected"][0]), [])
                w.write(json.dumps({"ts": r["ts"], "session": r["session"], "event": r["event"], "record": r["experience"]["injected"][0],
                                    "hits": hits, "trigger": text}, ensure_ascii=False) + "\n")
        print(f"標本 {min(a.sample, len(exp))} 件を {a.out} に書いた")
    if a.misses and a.misses_out:
        quiet = [r for r in rows if r["event"] == "UserPromptSubmit" and not (r.get("experience") or {}).get("injected")]
        n = 0
        with open(a.misses_out, "w") as w:
            for r in random.Random(0).sample(quiet, len(quiet)):
                prompt = prompt_of(transcript_events(r["session"]), r["query"])
                if not prompt.strip() or prompt.lstrip().startswith("<"):
                    continue
                w.write(json.dumps({"ts": r["ts"], "session": r["session"], "prompt": prompt}, ensure_ascii=False) + "\n")
                n += 1
                if n == a.misses:
                    break
        print(f"当たり漏れの標本 {n} 件を {a.misses_out} に書いた")


if __name__ == "__main__":
    main()

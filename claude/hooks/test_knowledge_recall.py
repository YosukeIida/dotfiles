# uv run --no-project --with pytest pytest claude/hooks/test_knowledge_recall.py
import json
import os
import subprocess
import sys
from pathlib import Path

HOOK = Path(__file__).with_name("knowledge-recall.py")


def note(dir, slug, title, description, status="draft", aliases=""):
    (dir / f"{slug}.md").write_text(
        f"---\ntype: Concept\ntitle: '{title}'\ndescription: '{description}'\naliases: '{aliases}'\nstatus: {status}\n---\n\n本文\n\n前提: {slug} の前提\n")


def run(tmp_path, event):
    env = dict(os.environ, KNOWLEDGE_DIR=str(tmp_path / "k"), KNOWLEDGE_RECALL_STATE=str(tmp_path / "state"),
               EXPERIENCE_DIR=str(tmp_path / "e"), EXPERIENCE_MANIFEST=str(tmp_path / "e" / "manifest.tsv"))
    event = {"cwd": str(tmp_path), **event}
    out = subprocess.run([sys.executable, HOOK], input=json.dumps(event), capture_output=True, text=True, env=env, check=True)
    return json.loads(out.stdout)["hookSpecificOutput"]["additionalContext"] if out.stdout.strip() else ""


def knowledge(tmp_path):
    k = tmp_path / "k"
    k.mkdir()
    # 語の重みはノート数で決まる。実物（約 200 枚）に近づけるため、関係のないノートで数を足す。
    for i in range(30):
        note(k, f"filler-{i}", f"別の話題 {i}", f"関係のない説明 {i}")
    note(k, "omlx-load-failure", "omlx は読み込みの失敗を覚えて 409 を返す", "brew services restart で直る")
    note(k, "docker-compose-volumes", "docker compose の volume は worktree ごとに空", "down -v は共有の volume も消す",
         aliases="named volume, ボリューム")
    note(k, "old-omlx", "omlx の古い挙動", "409 を返す", status="deprecated")
    (k / "2026-10-21_omlx-log.md").write_text("---\ntype: Work Log\ntitle: omlx 409\n---\n")


def prompt(text, session="s"):
    return {"hook_event_name": "UserPromptSubmit", "session_id": session, "prompt": text}


def test_prompt_lists_matching_concept_by_title_and_path(tmp_path):
    knowledge(tmp_path)
    ctx = run(tmp_path, prompt("omlx が 409 を返す"))
    assert "omlx は読み込みの失敗を覚えて 409 を返す" in ctx
    assert "brew services restart" not in ctx and "前提" not in ctx
    assert str(tmp_path / "k" / "omlx-load-failure.md") in ctx
    assert "古い挙動" not in ctx and "docker" not in ctx


def test_unrelated_prompt_injects_nothing(tmp_path):
    knowledge(tmp_path)
    assert run(tmp_path, prompt("それで進めて")) == ""


def test_ascii_terms_do_not_match_inside_words(tmp_path):
    knowledge(tmp_path)
    assert run(tmp_path, prompt("composed volumes")) == ""


def test_messages_not_typed_by_the_user_inject_nothing(tmp_path):
    knowledge(tmp_path)
    record(tmp_path / "e" / "global", "omlx-rule", "when-words: 'omlx'\n")
    for head in ('<hc from="t1 orchestrator">', '<pasted_content id="9f">\n<hc from="t1">', "<hc>", "<task-notification>\n",
                 "Another Claude session sent a message:\n<agent-message from=\"a\">", "<system-reminder>\nAnother Claude session sent a message",
                 "This session is being continued from a previous conversation", "Base directory for this skill: /x\n"):
        assert run(tmp_path, prompt(head + " omlx が 409 を返す")) == "", head
    for head in ("", "[Slack: Yosuke]\n", '<pasted_content id="9f">\n'):
        assert "- omlx-rule" in run(tmp_path, prompt(head + "omlx が 409 を返す", session="u" + str(len(head)))), head


def test_frontmatter_aliases_are_search_keys(tmp_path):
    knowledge(tmp_path)
    assert "docker compose" in run(tmp_path, prompt("named volume のボリュームが消えた"))


def test_same_note_is_not_repeated_until_compaction(tmp_path):
    knowledge(tmp_path)
    assert run(tmp_path, prompt("omlx が 409")) != ""
    assert run(tmp_path, prompt("omlx が 409")) == ""
    run(tmp_path, {"hook_event_name": "SessionStart", "session_id": "s", "source": "compact"})
    assert run(tmp_path, prompt("omlx が 409")) != ""


def failure(command, error, session="s"):
    return {"hook_event_name": "PostToolUseFailure", "session_id": session, "tool_name": "Bash",
            "tool_input": {"command": command}, "error": error}


def test_tool_failure_needs_a_strong_overlap(tmp_path):
    knowledge(tmp_path)
    note(tmp_path / "k", "openpyxl-read-only", "openpyxl の read_only では iter_rows の value が None になる", "xlsx の落とし穴")
    note(tmp_path / "k", "home-owner", "YosukeIida の workspace の置き場", "github.com の owner")
    strong = failure("uv run x.py", "Error: openpyxl read_only iter_rows value None xlsx")
    assert "openpyxl の read_only" in run(tmp_path, strong)
    assert run(tmp_path, failure("docker compose down -v", "Error: in use", "t")) == ""
    assert run(tmp_path, failure(f"ls {Path.home()}/workspace/github.com/YosukeIida/dotfiles", "Error: x", "u")) == ""


def test_successful_tool_use_never_searches_knowledge(tmp_path):
    knowledge(tmp_path)
    for tool, tool_input in (("Edit", {"file_path": "/srv/docker-compose-volumes/worktree.yml"}),
                             ("Bash", {"command": "cat /srv/docker-compose-volumes/worktree.yml"})):
        assert run(tmp_path, {"hook_event_name": "PostToolUse", "session_id": "s", "tool_name": tool, "tool_input": tool_input}) == ""


def record(dir, name, when="", why="前の判断で決めた", premise="今の構成", decision=None):
    dir.mkdir(parents=True, exist_ok=True)
    (dir / f"{name}.md").write_text(
        f"---\ntype: decision\nlast-verified: 2026-12-08\n{when}---\n"
        f"**判断**: {decision or name + ' のときはこうする'}\n**Why**: {why}\n**前提**（これが変わったら疑う）: {premise}\n**確度**: A\n関連: [[x]]\n\n根拠（session）．\n")


def experience(tmp_path):
    e = tmp_path / "e"
    record(e / "global", "handover-one-file", "when-words: 'HANDOVER, 引き継ぎ書'\nwhen-paths: '*/HANDOVER*.md'\n")
    record(e / "global", "no-when-record")
    record(e / "global", "push-rule", "when-commands: 'git push, mcp__slack'\n")
    record(e / "dotfiles", "dotfiles-only", "when-words: '引き継ぎ書, darwin-switch'\n")
    record(e / "drafts", "draft-record", "when-words: '引き継ぎ書'\n")
    record(e / "archive", "old-record", "when-words: '引き継ぎ書'\n")
    (e / "manifest.tsv").write_text("workspace/github.com/o/dotfiles\tdotfiles\n")
    (e / "GROUPS.md").write_text("<!--\ndotfiles, global-like\n-->\n## dotfiles\ndotfiles, dotfiles-private\n")
    return e


def test_prompt_word_injects_one_record_with_decision_why_premise_and_name(tmp_path):
    knowledge(tmp_path)
    e = experience(tmp_path)
    ctx = run(tmp_path, prompt("今日の引き継ぎ書を書いて"))
    assert "- handover-one-file" in ctx and "**Why**: 前の判断で決めた" in ctx and "**前提**" in ctx and "**確度**: A" in ctx
    assert "「前提が外れた: handover-one-file」" in ctx
    assert str(e / "global" / "handover-one-file.md") in ctx
    assert "dotfiles-only" not in ctx and "draft-record" not in ctx and "old-record" not in ctx
    assert "根拠" not in ctx and "関連" not in ctx


def test_record_without_when_or_without_match_is_never_injected(tmp_path):
    knowledge(tmp_path)
    experience(tmp_path)
    assert run(tmp_path, prompt("no-when-record のときはどうする")) == ""
    assert run(tmp_path, prompt("handovers を見て")) == ""


def test_repo_scope_comes_from_manifest_and_groups(tmp_path):
    knowledge(tmp_path)
    experience(tmp_path)
    repo = tmp_path / "workspace/github.com/o/dotfiles-private"
    repo.mkdir(parents=True)
    ctx = run(tmp_path, {**prompt("darwin-switch の後で"), "cwd": str(repo)})
    assert "- dotfiles-only" in ctx


def test_worktree_resolves_to_its_main_repo(tmp_path):
    knowledge(tmp_path)
    experience(tmp_path)
    main = tmp_path / "workspace/github.com/o/dotfiles"
    main.mkdir(parents=True)
    git = lambda *a: subprocess.run(["git", "-C", str(main), *a], check=True, capture_output=True)
    git("init", "-q")
    git("-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-q", "--allow-empty", "-m", "init")
    git("worktree", "add", "-q", str(tmp_path / "wt" / "unit"))
    assert "- dotfiles-only" in run(tmp_path, {**prompt("darwin-switch の後で"), "cwd": str(tmp_path / "wt" / "unit")})


def test_next_matching_record_comes_after_the_first_is_seen(tmp_path):
    knowledge(tmp_path)
    experience(tmp_path)
    repo = tmp_path / "workspace/github.com/o/dotfiles"
    repo.mkdir(parents=True)
    first = run(tmp_path, {**prompt("引き継ぎ書と HANDOVER を直して"), "cwd": str(repo)})
    assert "- handover-one-file" in first and "dotfiles-only" not in first
    second = run(tmp_path, {**prompt("引き継ぎ書を直して"), "cwd": str(repo)})
    assert "- dotfiles-only" in second
    assert run(tmp_path, {**prompt("引き継ぎ書を直して"), "cwd": str(repo)}) == ""


def test_tool_paths_and_commands_match_globs_and_prefixes(tmp_path):
    knowledge(tmp_path)
    experience(tmp_path)
    edit = {"hook_event_name": "PostToolUse", "session_id": "a", "tool_name": "Write", "tool_input": {"file_path": "docs/HANDOVER.md"}}
    assert "- handover-one-file" in run(tmp_path, edit)
    push = {"hook_event_name": "PostToolUse", "session_id": "b", "tool_name": "Bash",
            "tool_input": {"command": "cd x && GIT_SSH=ssh git push origin main"}}
    assert "- push-rule" in run(tmp_path, push)
    pushy = {"hook_event_name": "PostToolUse", "session_id": "c", "tool_name": "Bash", "tool_input": {"command": "git pushd"}}
    assert run(tmp_path, pushy) == ""
    slack = {"hook_event_name": "PostToolUse", "session_id": "d", "tool_name": "mcp__slack-nutmeg__slack_send_message", "tool_input": {}}
    assert "- push-rule" in run(tmp_path, slack)


def test_long_record_keeps_decision_and_premise_and_fits_the_budget(tmp_path):
    knowledge(tmp_path)
    e = tmp_path / "e"
    record(e / "global", "long-why", "when-words: 'omlx'\n", why="長い理由。" * 600, premise="前提の全文")
    ctx = run(tmp_path, prompt("omlx が 409 を返す"))
    assert "**判断**: long-why のときはこうする" in ctx and "前提の全文" in ctx and "**確度**: A" in ctx
    assert "…" in ctx and len(ctx) <= 2000
    assert "omlx は読み込みの失敗" not in ctx


def test_experience_and_knowledge_share_one_output(tmp_path):
    knowledge(tmp_path)
    record(tmp_path / "e" / "global", "omlx-rule", "when-words: 'omlx'\n")
    ctx = run(tmp_path, prompt("omlx が 409 を返す"))
    assert ctx.index("- omlx-rule") < ctx.index("omlx は読み込みの失敗を覚えて 409 を返す")


def test_paths_count_only_when_a_file_is_written(tmp_path):
    knowledge(tmp_path)
    record(tmp_path / "e" / "global", "agents-md", "when-paths: '*/AGENTS.md'\n")
    use = lambda tool, tool_input, session: run(tmp_path, {"hook_event_name": "PostToolUse", "session_id": session, "tool_name": tool, "tool_input": tool_input})
    assert use("Read", {"file_path": "/x/AGENTS.md"}, "a") == ""
    assert use("Bash", {"command": "cat /x/AGENTS.md"}, "a") == ""
    assert "- agents-md" in use("Edit", {"file_path": "/x/AGENTS.md"}, "a")
    patch = "*** Begin Patch\n*** Update File: {}\n@@\n+/x/AGENTS.md\n*** End Patch"
    assert use("apply_patch", {"command": patch.format("README.md")}, "b") == ""
    assert "- agents-md" in use("apply_patch", {"command": patch.format("AGENTS.md")}, "b")

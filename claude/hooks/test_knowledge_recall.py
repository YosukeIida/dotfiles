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


def test_prompt_pulls_matching_concept_with_premise_and_path(tmp_path):
    knowledge(tmp_path)
    ctx = run(tmp_path, prompt("omlx が 409 を返す"))
    assert "omlx は読み込みの失敗を覚えて 409 を返す" in ctx
    assert "前提: omlx-load-failure の前提" in ctx
    assert str(tmp_path / "k" / "omlx-load-failure.md") in ctx
    assert "古い挙動" not in ctx and "docker" not in ctx


def test_unrelated_prompt_injects_nothing(tmp_path):
    knowledge(tmp_path)
    assert run(tmp_path, prompt("それで進めて")) == ""


def test_ascii_terms_do_not_match_inside_words(tmp_path):
    knowledge(tmp_path)
    assert run(tmp_path, prompt("composed volumes")) == ""


def test_home_and_repo_root_in_paths_do_not_match(tmp_path):
    knowledge(tmp_path)
    note(tmp_path / "k", "owner-profile", "YosukeIida の workspace の置き場", "github.com の owner")
    cmd = {"hook_event_name": "PostToolUse", "session_id": "s", "tool_name": "Bash",
           "tool_input": {"command": f"ls {Path.home()}/workspace/github.com/YosukeIida/dotfiles"}}
    assert run(tmp_path, cmd) == ""


def test_frontmatter_aliases_are_search_keys(tmp_path):
    knowledge(tmp_path)
    assert "docker compose" in run(tmp_path, prompt("named volume のボリュームが消えた"))


def test_same_note_is_not_repeated_until_compaction(tmp_path):
    knowledge(tmp_path)
    assert run(tmp_path, prompt("omlx が 409")) != ""
    assert run(tmp_path, prompt("omlx が 409")) == ""
    run(tmp_path, {"hook_event_name": "SessionStart", "session_id": "s", "source": "compact"})
    assert run(tmp_path, prompt("omlx が 409")) != ""


def test_tool_failure_uses_command_and_error_lines_only(tmp_path):
    knowledge(tmp_path)
    failed = {"hook_event_name": "PostToolUseFailure", "session_id": "s", "tool_name": "Bash",
              "tool_input": {"command": "docker compose down -v"}, "error": "Error: volume in use"}
    assert "docker compose" in run(tmp_path, failed)
    read = {"hook_event_name": "PostToolUse", "session_id": "t", "tool_name": "Read",
            "tool_input": {"file_path": "/x/a.txt"}, "tool_response": "Error: docker compose worktree volume"}
    assert run(tmp_path, read) == ""


def test_successful_tool_use_searches_paths_not_command_text(tmp_path):
    knowledge(tmp_path)
    script = {"hook_event_name": "PostToolUse", "session_id": "s", "tool_name": "Bash",
              "tool_input": {"command": "python3 - <<'EOF'\nprint('docker compose volume worktree')\nEOF"}}
    assert run(tmp_path, script) == ""
    edit = {"hook_event_name": "PostToolUse", "session_id": "s", "tool_name": "Edit",
            "tool_input": {"file_path": "/srv/app/docker-compose-volumes/worktree.yml"}}
    assert "docker compose" in run(tmp_path, edit)


def test_scratchpad_and_herdr_worktree_prefixes_do_not_match(tmp_path):
    knowledge(tmp_path)
    note(tmp_path / "k", "herdr-scratchpad", "herdr の workspaces と scratchpad の置き場", "experience-recall の単位")
    read = {"hook_event_name": "PostToolUse", "session_id": "s", "tool_name": "Read",
            "tool_input": {"file_path": f"{Path.home()}/herdr/workspaces/dotfiles/experience-recall/a.txt"}}
    assert run(tmp_path, read) == ""
    scratch = {"hook_event_name": "PostToolUse", "session_id": "s", "tool_name": "Read",
               "tool_input": {"file_path": "/private/tmp/claude-501/-Users-o-herdr-workspaces/0a1b/scratchpad/a.txt"}}
    assert run(tmp_path, scratch) == ""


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


def test_relative_file_named_in_a_command_counts_as_a_path(tmp_path):
    knowledge(tmp_path)
    record(tmp_path / "e" / "global", "agents-md", "when-paths: '*/AGENTS.md'\n")
    (tmp_path / "AGENTS.md").write_text("x")
    head = {"hook_event_name": "PostToolUse", "session_id": "s", "tool_name": "Bash", "tool_input": {"command": "head -3 AGENTS.md"}}
    assert "- agents-md" in run(tmp_path, head)
    missing = {"hook_event_name": "PostToolUse", "session_id": "t", "tool_name": "Bash", "tool_input": {"command": "echo AGENTS.md > /dev/null"}}
    (tmp_path / "AGENTS.md").unlink()
    assert run(tmp_path, missing) == ""

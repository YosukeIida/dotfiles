// 発言を受けたら Claude Code・Codex と同じ差し込みのスクリプト（knowledge-recall.py）を呼び，
// 返った文脈をそのセッションのモデルの呼び出しごとに system へ足す．
// 道具の実行後の差し込みは入れない: execute.after の event に道具の名前と入力が載るかが，opencode の文書に書かれていない．
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const SCRIPT = fileURLToPath(new URL("../../../claude/hooks/knowledge-recall.py", import.meta.url));

function recall(event) {
  const r = spawnSync("uv", ["run", "--quiet", "--no-project", "--script", SCRIPT], {
    input: JSON.stringify(event),
    encoding: "utf8",
    timeout: 20000,
  });
  if (r.status !== 0 || !r.stdout.trim()) return "";
  try {
    return JSON.parse(r.stdout).hookSpecificOutput.additionalContext ?? "";
  } catch {
    return "";
  }
}

export default {
  id: "agent-context",
  async setup(ctx) {
    await ctx.session.hook("prompt", (event) => {
      const text = event.prompt?.text;
      if (!text) return;
      const context = recall({
        hook_event_name: "UserPromptSubmit",
        session_id: event.sessionID ?? `opencode-${process.pid}`,
        cwd: process.cwd(),
        prompt: text,
      });
      if (context) event.metadata = { ...event.metadata, agentContext: context };
    });
    // context の hook の変更はその呼び出しにしか効かないので，毎回，発言に付けた文脈をすべて足し直す．
    await ctx.session.hook("context", (event) => {
      for (const m of event.messages ?? []) {
        const context = (m.metadata ?? m.info?.metadata)?.agentContext;
        if (context) event.system.push({ type: "text", text: context });
      }
    });
  },
};

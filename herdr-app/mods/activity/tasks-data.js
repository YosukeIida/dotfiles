// Groups a repo's backlog tasks for the Tasks view, next to what the seats and git show.
// Pure: no herdr imports, so tests/tasks-data.test.mjs runs it with plain data.

export const STALE_MS = 60 * 60 * 1000;
export const DONE_DAYS = 7;

export const GROUPS = [
  { id: "waiting", title: "あなたの判断待ち" },
  { id: "doing", title: "実装中" },
  { id: "review", title: "レビュー中" },
  { id: "next", title: "次に着手" },
  { id: "other", title: "その他" },
  { id: "done", title: "完了" },
];

const GROUP_OF = { "Blocked": "waiting", "In Progress": "doing", "Review": "review", "To Do": "next", "Done": "done" };

export const unitOf = (task) => (task.labels ?? []).find((l) => l.startsWith("unit:"))?.slice(5) ?? null;

const time = (iso) => (iso ? Date.parse(iso) : NaN);

// tasks: `backlog task list --json` tasks. units: unit -> { ahead, merged, activityMs }.
// seats: unit -> [{ address, role, status }]. blockedAgents: blocked agents of this repo with no task.
export function groupTasks(tasks, { units = {}, seats = {}, blockedAgents = [], now = Date.now() } = {}) {
  const titles = new Map(tasks.map((t) => [t.id, t.title]));
  const rows = Object.fromEntries(GROUPS.map((g) => [g.id, []]));
  for (const task of tasks) {
    if (task.archived) continue;
    const unit = unitOf(task), u = (unit && units[unit]) || {}, mine = (unit && seats[unit]) || [];
    const marks = [];
    if (u.ahead > 0 && !u.merged) marks.push({ kind: "unmerged", text: `未統合 ${u.ahead}` });
    if (task.status === "Review" && u.merged) marks.push({ kind: "merged-unapproved", text: "統合済み・未承認" });
    if ((task.status === "In Progress" || task.status === "Review") && u.activityMs && now - u.activityMs > STALE_MS)
      marks.push({ kind: "stale", text: `${Math.floor((now - u.activityMs) / 60000)}分 新しい成果なし` });
    if (mine.some((s) => s.status === "blocked")) marks.push({ kind: "seat-blocked", text: "席が判断待ち" });
    let group = GROUP_OF[task.status] ?? "other";
    if (group === "done" && now - (time(task.updatedAt) || time(task.createdAt) || now) > DONE_DAYS * 86400000) continue;
    if (group !== "done" && marks.some((m) => m.kind === "seat-blocked")) group = "waiting";
    rows[group].push({
      id: task.id, title: task.title, status: task.status, unit,
      parent: task.parentTaskId ? titles.get(task.parentTaskId) ?? task.parentTaskId : null,
      seat: mine.find((s) => s.status === "blocked") ?? mine.find((s) => s.status === "working") ?? mine[0] ?? null,
      reason: task.reason ?? null,
      ref: (task.references ?? []).find((r) => r.startsWith("/")) ?? null,
      marks,
    });
  }
  for (const a of blockedAgents) rows.waiting.push({ id: a.address, title: a.title, status: "Blocked", unit: null, parent: null, seat: a, ref: null, marks: [{ kind: "seat-blocked", text: "席が判断待ち" }] });
  return GROUPS.map((g) => ({ ...g, rows: rows[g.id] })).filter((g) => g.rows.length);
}

// One line per unit from the shell probe: unit, branch, ahead, merged, commit secs, report secs.
export function parseUnits(stdout) {
  const out = {};
  for (const line of stdout.split("\n").filter(Boolean)) {
    const [unit, branch, ahead, merged, commit, report] = line.split("\t");
    const secs = Math.max(Number(commit) || 0, Number(report) || 0);
    out[unit] = { branch: branch || null, ahead: Number(ahead) || 0, merged: merged === "1", activityMs: secs ? secs * 1000 : null };
  }
  return out;
}

const lines = (text) => (text ?? "").split("\n").map((l) => l.trim()).filter(Boolean);
export const lastLine = (text) => lines(text).pop() ?? null;

// The detail pane's selectable body: one Markdown text, one paragraph per source line, and the
// UTF-16 range of the question to the user so the view can paint it.
export function detailMarkdown(d, status) {
  let md = "", ask = null;
  const label = (text) => { md += `**${text}**\n\n`; };
  const body = (text) => { md += `${text}\n\n`; };
  label("要点");
  body(d.description ? lines(d.description).join("\n\n") : "（description が書かれていない）");
  const note = lastLine(d.implementationNotes);
  if (note) {
    label(status === "Blocked" ? "あなたに聞いていること" : "いまの状況");
    if (status === "Blocked") ask = [md.length, md.length + note.length];
    body(note);
  }
  const ac = d.acceptanceCriteria ?? [];
  if (ac.length) {
    label(`完了の条件 ${ac.filter((a) => a.checked).length}/${ac.length}`);
    body(ac.map((a) => `${a.checked ? "✓" : "○"} ${a.text}`).join("\n\n"));
  }
  if (d.finalSummary) { label("結果"); body(lines(d.finalSummary).join("\n\n")); }
  return { md: md.trimEnd(), ask };
}

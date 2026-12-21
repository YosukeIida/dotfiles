import { groupTasks, parseUnits, detailMarkdown } from "../mods/activity/tasks-data.js";
const eq = (a, b, what) => { const [x, y] = [JSON.stringify(a), JSON.stringify(b)]; if (x !== y) { console.error("FAIL", what, x, "!=", y); process.exitCode = 1; } };

const now = Date.parse("2026-12-14T12:00:00Z");
const task = (id, status, unit, extra = {}) => ({ id, title: id, status, labels: unit ? [`unit:${unit}`] : [], references: [], createdAt: "2026-12-14T10:00:00Z", ...extra });
const tasks = [
  task("T1", "Review", "merged"),
  task("T2", "In Progress", "open"),
  task("T3", "Blocked", "ask"),
  task("T4", "In Progress", "seatwait"),
  task("T5", "Done", "old", { createdAt: "2026-11-01T00:00:00Z" }),
  task("T6", "Done", "new", { references: ["notes.md", "/r/new-review-1.md"] }),
  task("T7", "To Do", null, { parentTaskId: "T2" }),
];
const units = parseUnits([
  "merged\tfix/a\t0\t1\t\t",
  `open\tdocs/b\t2\t\t${(now - 61 * 60000) / 1000}\t`,
].join("\n"));
const seats = { seatwait: [{ address: "t9", role: "review", status: "blocked" }] };
const groups = groupTasks(tasks, { units, seats, blockedAgents: [{ address: "t8", title: "loose", status: "blocked" }], now });
const by = Object.fromEntries(groups.map((g) => [g.id, g.rows]));

eq(groups.map((g) => g.id), ["waiting", "doing", "review", "next", "done"], "group order, empty groups dropped");
eq(by.waiting.map((r) => r.id), ["T3", "T4", "t8"], "Blocked, a task whose seat is blocked, and a loose blocked agent wait on the user");
eq(by.review[0].marks.map((m) => m.text), ["統合済み・未承認"], "merged without approval stays in review");
eq(by.doing[0].marks.map((m) => m.text), ["未統合 2", "61分 新しい成果なし"], "unmerged commits and stale work");
eq(by.done.map((r) => r.id), ["T6"], "done older than 7 days is hidden");
eq(by.done[0].ref, "/r/new-review-1.md", "ref is the first absolute reference");
eq(by.next[0].parent, "T2", "subtask shows its parent");
eq(by.waiting[1].seat.address, "t9", "the blocked seat is the row's seat");

const blocked = detailMarkdown({ description: "問題: A\n\n なぜ: B", implementationNotes: "古い\n<hc> を push した", acceptanceCriteria: [{ text: "x", checked: true }, { text: "y", checked: false }] }, "Blocked");
eq(blocked.md, "**要点**\n\n問題: A\n\nなぜ: B\n\n**あなたに聞いていること**\n\n<hc> を push した\n\n**完了の条件 1/2**\n\n✓ x\n\n○ y", "detail markdown: a paragraph per line, last note line, criteria");
eq(blocked.md.slice(...blocked.ask), "<hc> を push した", "ask range covers the question");
const doing = detailMarkdown({ implementationNotes: "進行中", finalSummary: "済" }, "In Progress");
eq([doing.md, doing.ask], ["**要点**\n\n（description が書かれていない）\n\n**いまの状況**\n\n進行中\n\n**結果**\n\n済", null], "not blocked: status, no ask range");

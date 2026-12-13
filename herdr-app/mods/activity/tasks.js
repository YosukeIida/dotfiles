// Tasks: the active space's repo's backlog tasks, next to what its agent seats and git show.
// A task's status is what the orchestrator reported (backlog/); the marks are what git and the
// seats show (unmerged commits, merged without review approval, no new work for 60 minutes,
// a seat waiting on the person). Click: the task's seat, else its first reference file.
import { div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { exec, readTextFile, watchFolder, agents, panes, terminals, spaces, run, theme, window } from "herdr";
import { viewHeader, iconButton, statusMark, openInEditor, basename } from "./common.js";
import { ago } from "./sessions.js";
import { groupTasks, parseUnits, unitOf } from "./tasks-data.js";

const TEAMS = `printf 'HOME\\t%s\\n' "$HOME"
cd "$HOME/.config/herdr-agent-team" 2>/dev/null || exit 0
for f in *.json; do [ -f "$f" ] || continue; t=\${f%.json}
  printf '%s\\t%s\\t%s\\n' "$t" "$(tr -d '\\n' < "$f")" "$(tr -d '\\n' < "$t/seats.json" 2>/dev/null)"
done`;

const PROBE = `main=$1 integ=$2 ws=$3 rep=$4; shift 4
for u; do d="$ws/$u" b= a= m= c= r= o=
  if [ -d "$d" ]; then b=$(git -C "$d" branch --show-current 2>/dev/null)
    if [ -n "$b" ]; then a=$(git -C "$main" rev-list --count "$integ..$b" 2>/dev/null)
      o=$(git -C "$main" reflog show --format=%H "refs/heads/$b" 2>/dev/null | tail -n 1)
      [ -n "$o" ] && [ "$(git -C "$main" rev-list --count "$o..$b" 2>/dev/null)" -gt 0 ] && git -C "$main" merge-base --is-ancestor "$b" "$integ" 2>/dev/null && m=1; fi
    c=$(git -C "$d" log -1 --format=%ct 2>/dev/null); fi
  f=$(ls -t "$rep/reports/$u"* "$rep/envelopes/$u-"* 2>/dev/null | head -n 1); [ -n "$f" ] && r=$(date -r "$f" +%s)
  printf '%s\\t%s\\t%s\\t%s\\t%s\\t%s\\n' "$u" "$b" "$a" "$m" "$c" "$r"
done`;

const STATUS_MARK = { Done: "done", Blocked: "blocked" };
const parse = (s) => { try { return JSON.parse(s); } catch { return null; } };

export default class Tasks {
  init(_props, cx) {
    this.data = null; this.error = null; this.loadedAt = null; this.key = null; this.open = new Set(); this.sel = null; this.detail = null;
    cx.timer.every(30000, (cx) => { if (window()?.visible !== false) this.load(cx); });
  }

  release() { this.watch?.cancel(); }

  space() { return spaces().find((s) => s.active) ?? null; }

  load(cx) {
    const s = this.space(), folder = s?.folder || null, on = s?.machine ?? null, key = JSON.stringify([folder, on]);
    if (key !== this.key) { this.key = key; this.data = null; this.error = null; this.sel = null; this.detail = null; this.watch?.cancel(); this.watch = null; }
    if (this.loading || !folder) return;
    this.loading = true;
    cx.spawn(async (cx) => {
      try {
        const common = await exec("git", ["rev-parse", "--path-format=absolute", "--git-common-dir"], { cwd: folder, on });
        if (common.code !== 0) { this.data = { none: "gitのrepoではありません" }; return; }
        const main = common.stdout.trim().replace(/\/\.git\/?$/, "");
        if ((await readTextFile(`${main}/backlog/config.yml`, { on })) === null) { this.data = { none: `${basename(main)}にはbacklog/がありません`, main }; return; }
        const integ = (await exec("git", ["-C", main, "branch", "--show-current"], { on })).stdout.trim();
        const list = await exec("backlog", ["task", "list", "--json"], { cwd: main, on });
        if (list.code !== 0) throw new Error(list.stderr.trim() || "backlog task list が失敗した");
        const tasks = parse(list.stdout)?.tasks ?? [];
        for (const t of tasks.filter((t) => t.status === "Blocked")) {
          const v = await exec("backlog", ["task", "view", t.id, "--json"], { cwd: main, on });
          t.reason = (parse(v.stdout)?.task?.implementationNotes ?? "").trim().split("\n").pop() || null;
        }
        const teams = await exec("sh", ["-c", TEAMS], { on });
        if (teams.code !== 0) throw new Error(teams.stderr.trim() || "チームの設定を読めない");
        const lines = teams.stdout.split("\n").filter(Boolean).map((l) => l.split("\t"));
        const home = lines.find((l) => l[0] === "HOME")?.[1] ?? "";
        const team = lines.find((l) => l[0] !== "HOME" && parse(l[1])?.repo === main);
        const rep = team ? `${home}/.config/herdr-agent-team/${team[0]}` : "";
        const units = [...new Set(tasks.map(unitOf).filter(Boolean))];
        const probe = units.length ? await exec("sh", ["-c", PROBE, "sh", main, integ, `${home}/herdr/workspaces/${basename(main)}`, rep, ...units], { on }) : { code: 0, stdout: "" };
        if (probe.code !== 0) throw new Error(probe.stderr.trim() || "worktreeの状態を読めない");
        this.data = { main, integ, tasks, units: parseUnits(probe.stdout), team: team?.[0] ?? null, seats: parse(team?.[2]) ?? {} };
        this.error = null; this.loadedAt = Date.now();
        if (!on && !this.watch) this.follow(`${main}/backlog/tasks`, cx);
      } catch (e) { this.error = String(e?.message ?? e); }
      finally { this.loading = false; cx.notify(); }
    });
  }

  follow(dir, cx) {
    cx.spawn(async (cx) => {
      while (this.key && dir.startsWith(this.data?.main ?? "\0")) {
        this.watch = watchFolder(dir);
        const changed = await this.watch;
        if (!changed.length) return;
        this.load(cx);
      }
    });
  }

  // Seats of each unit (herdr-agent-team roles from seats.json, pstack-hc children by name),
  // and blocked agents of this repo that belong to no unit.
  live() {
    const d = this.data, byAddr = new Map(agents().map((a) => [a.address, a])), seats = {};
    const add = (unit, t, role) => { const a = byAddr.get(t.address); (seats[unit] ??= []).push({ address: t.address, role, status: a?.status ?? t.status, title: a?.title ?? t.name }); };
    for (const t of terminals()) {
      if (t.state !== "live") continue;
      const role = t.labels?.["herdr-team.role"];
      if (d.team && role && t.name === `${d.team}-${role}` && d.seats[role]) add(d.seats[role], t, role);
      else if (t.labels?.["pstack-hc"] && t.name) add(t.name, t, "pstack");
    }
    const taken = new Set(Object.values(seats).flat().map((s) => s.address));
    const cwd = new Map(panes().map((p) => [p.terminal, p.cwd]));
    const ws = `/herdr/workspaces/${basename(d.main)}/`;
    const blockedAgents = agents().filter((a) => a.status === "blocked" && !taken.has(a.address))
      .filter((a) => { const c = cwd.get(a.address) ?? ""; return c === d.main || c.startsWith(`${d.main}/`) || c.includes(ws); })
      .map((a) => ({ address: a.address, title: `${a.program?.name ?? "agent"} · ${a.tab_name}`, status: "blocked", role: null }));
    return { seats, blockedAgents };
  }

  section(g, t) {
    const closed = g.id === "done" ? !this.open.has(g.id) : this.open.has(`-${g.id}`);
    const toggle = (cx) => { const k = g.id === "done" ? g.id : `-${g.id}`; this.open.has(k) ? this.open.delete(k) : this.open.add(k); cx.notify(); };
    return [
      h_flex().id(`tk-sec-${g.id}`).h(26).flex_none().pl(10).pr(8).mt(4).gap(4).items_center().cursor_pointer()
        .on_click((_e, cx) => toggle(cx))
        .child(div().w(12).text_size(10).text_color(t.dim).child(closed ? "▸" : "▾"))
        .child(div().flex_1().text_size(11).font_semibold().text_color(g.id === "waiting" ? t.blocked : t.muted).child(`${g.title} ${g.rows.length}`)),
      ...(closed ? [] : g.rows.map((r) => this.row(r, t))),
    ];
  }

  row(r, t) {
    const age = this.data.units[r.unit]?.activityMs;
    const right = [r.seat?.role, age ? ago(age) : null].filter(Boolean).join(" · ");
    const sub = r.reason ?? [r.parent ? `${r.parent} ›` : null, r.unit].filter(Boolean).join(" ");
    const warn = (m) => m.kind === "stale" || m.kind === "seat-blocked";
    return v_flex().id(`tk-${r.id}`).flex_none().mx(4).px(8).py(4).gap(1).rounded(7).cursor_pointer()
      .bg(this.sel?.id === r.id ? t.selected : t.chrome).hover((s) => s.bg(t.hover))
      .on_click((_e, cx) => this.select(r, cx))
      .child(h_flex().gap(7).items_center()
        .child(statusMark(r.seat?.status ?? STATUS_MARK[r.status] ?? null, t))
        .child(div().flex_1().min_w(0).truncate().child(r.title))
        .child(div().flex_none().text_size(11).text_color(t.dim).child(right)))
      .when(Boolean(sub || r.marks.length), (el) => el.child(h_flex().pl(21).gap(6).min_w(0).text_size(11)
        .when(Boolean(sub), (e) => e.child(div().min_w(0).truncate().text_color(t.dim).child(sub)))
        .children(r.marks.map((m) => div().flex_none().text_color(warn(m) ? t.blocked : t.muted).child(m.text)))));
  }

  select(r, cx) {
    if (this.sel?.id === r.id) { this.sel = null; cx.notify(); return; }
    this.sel = r; this.detail = null; cx.notify();
    if (!r.id.startsWith("TASK-") && !/^[A-Z]+-\d/.test(r.id)) return;
    const main = this.data.main, on = this.space()?.machine ?? null;
    cx.spawn(async (cx) => {
      const v = await exec("backlog", ["task", "view", r.id, "--json"], { cwd: main, on });
      if (this.sel?.id === r.id && this.data?.main === main) { this.detail = parse(v.stdout)?.task ?? { error: v.stderr.trim() || "読めない" }; cx.notify(); }
    });
  }

  openFile(path) {
    openInEditor({ kind: "file", path, root: path.slice(0, path.lastIndexOf("/")), rel: basename(path), on: this.space()?.machine ?? null });
  }

  pane(t) {
    const r = this.sel, d = this.detail;
    const label = (text) => div().mt(10).mb(2).text_size(10.5).font_semibold().text_color(t.dim).child(text);
    const para = (text, color) => v_flex().gap(2).children(text.split("\n").map((l) => l.trim()).filter(Boolean)
      .map((l) => div().text_color(color ?? t.foreground).child(l.replace(/^[-*]\s+/, "・").replace(/\*\*|`/g, ""))));
    const last = (text) => (text ?? "").trim().split("\n").map((l) => l.trim()).filter(Boolean).pop() ?? null;
    const ac = d?.acceptanceCriteria ?? [];
    const refs = [...(d?.references ?? []).filter((x) => x.startsWith("/")), ...(d?.path ? [`${this.data.main}/${d.path}`] : [])];
    const link = (path, text) => h_flex().id(`tk-ref-${path}`).gap(6).items_center().cursor_pointer().rounded(5).px(4).py(1)
      .hover((s) => s.bg(t.hover)).on_click(() => this.openFile(path))
      .child(div().min_w(0).truncate().text_color(t.accent ?? t.foreground).child(text));
    return v_flex().id("tasks-detail").flex_1().min_h(0).border_t(1).border_color(t.border)
      .child(h_flex().flex_none().h(30).pl(12).pr(6).gap(6).items_center()
        .child(statusMark(r.seat?.status ?? STATUS_MARK[r.status] ?? null, t))
        .child(div().flex_1().min_w(0).truncate().font_semibold().child(r.title))
        .when(Boolean(r.seat), (el) => el.child(iconButton("tk-seat", "terminal", `${r.seat.role ?? "席"}の端末へ`, () => run("agent.focus", { terminal: r.seat.address }))))
        .child(iconButton("tk-close", "x", "閉じる", (_e, cx) => { this.sel = null; cx.notify(); })))
      .child(v_flex().id("tasks-detail-body").flex_1().min_h(0).overflow_y_scrollbar().px(14).pb(12).text_size(12)
        .child(div().text_size(11).text_color(t.dim).child([r.id, r.status, r.unit, r.parent ? `親: ${r.parent}` : null].filter(Boolean).join(" · ")))
        .when(r.marks.length > 0, (el) => el.child(h_flex().mt(4).gap(8).text_size(11).children(r.marks.map((m) => div().text_color(t.blocked).child(m.text)))))
        .when(!d, (el) => el.child(div().mt(10).text_color(t.dim).child(r.seat && !r.unit ? "taskに結び付かない席．右上のボタンで端末へ" : "読み込み中…")))
        .when(Boolean(d?.error), (el) => el.child(div().mt(10).text_color(t.blocked).child(d.error)))
        .when(Boolean(d && !d.error), (el) => el
          .child(label("要点"))
          .child(d.description ? para(d.description) : div().text_color(t.dim).child("（description が書かれていない）"))
          .when(r.status === "Blocked" && Boolean(last(d.implementationNotes)), (e) => e.child(label("あなたに聞いていること")).child(para(last(d.implementationNotes), t.blocked)))
          .when(r.status !== "Blocked" && Boolean(last(d.implementationNotes)), (e) => e.child(label("いまの状況")).child(para(last(d.implementationNotes))))
          .when(ac.length > 0, (e) => e.child(label(`完了の条件 ${ac.filter((a) => a.checked).length}/${ac.length}`))
            .children(ac.map((a) => h_flex().gap(6).items_start().child(div().flex_none().text_color(a.checked ? t.done ?? t.muted : t.dim).child(a.checked ? "✓" : "○")).child(div().flex_1().min_w(0).text_color(a.checked ? t.dim : t.foreground).child(a.text)))))
          .when(Boolean(d.finalSummary), (e) => e.child(label("結果")).child(para(d.finalSummary)))
          .when(refs.length > 0, (e) => e.child(label("根拠のファイル")).children(refs.map((x) => link(x, x === refs[refs.length - 1] && d.path ? "task のファイル（全文）" : basename(x)))))));
  }

  render(cx) {
    if (!this.loading && JSON.stringify([this.space()?.folder || null, this.space()?.machine ?? null]) !== this.key) this.load(cx);
    const t = theme(), d = this.data;
    const note = (text, color) => div().px(14).py(6).text_size(12).text_color(color ?? t.dim).child(text);
    const groups = d?.tasks ? groupTasks(d.tasks, { units: d.units, ...this.live() }) : [];
    const stamp = this.loadedAt ? new Date(this.loadedAt).toTimeString().slice(0, 5) : null;
    return v_flex().id("activity-tasks").size_full().min_h(0).bg(t.chrome).text_color(t.foreground).text_size(12.5)
      .child(viewHeader(d?.main ? `Tasks · ${basename(d.main)}${d.integ ? ` (${d.integ})` : ""}` : "Tasks", [
        iconButton("tk-refresh", "refresh", "読み直す", (_e, cx) => this.load(cx)),
      ]))
      .when(Boolean(this.error), (el) => el.child(note(`読めない${stamp ? `（最後に読んだのは ${stamp}）` : ""}: ${this.error}`, t.blocked)))
      .child(v_flex().id("tasks-list").flex_1().min_h(0).overflow_y_scrollbar().pb(8)
        .when(!this.space()?.folder, (el) => el.child(note("このspaceにはフォルダがありません")))
        .when(Boolean(d?.none), (el) => el.child(note(d.none)))
        .when(!d && !this.error && Boolean(this.space()?.folder), (el) => el.child(note("読み込み中…")))
        .when(Boolean(d?.tasks) && !groups.length, (el) => el.child(note("表示するtaskがありません")))
        .children(groups.flatMap((g) => this.section(g, t))))
      .when(Boolean(this.sel), (el) => el.child(this.pane(t)))
      .when(!this.sel, (el) => el.child(div().flex_none().px(14).py(4).border_t(1).border_color(t.border).text_size(10.5).text_color(t.dim)
        .child("状態はbacklogの申告．印はgitと席から．押すと下に中身を出す")));
  }
}

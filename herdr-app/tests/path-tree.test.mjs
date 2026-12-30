import { treeRows } from "../mods/activity/path-tree.js";
const eq = (a, b, what) => { const [x, y] = [JSON.stringify(a), JSON.stringify(b)]; if (x !== y) { console.error("FAIL", what, x, "!=", y); process.exitCode = 1; } };

const paths = ["z.html", "docs/slides/b/deck.html", "docs/papers/wiss/main.html", "docs/slides/a/deck.html", "docs/slides/index.html"];
const show = (closed) => treeRows(paths, new Set(closed)).map((r) => "  ".repeat(r.depth) + r.name + (r.dir ? (r.open ? " v" : " >") : ""));

eq(show([]), ["docs v", "  papers/wiss v", "    main.html", "  slides v", "    a v", "      deck.html", "    b v", "      deck.html", "    index.html", "z.html"], "folders first, single-child folders joined");
eq(show(["docs/slides", "docs/papers/wiss"]), ["docs v", "  papers/wiss >", "  slides >", "z.html"], "closed folders hide their contents");
eq(treeRows(paths).filter((r) => !r.dir).map((r) => r.path).sort(), [...paths].sort(), "file rows keep the full path");
eq(treeRows([]), [], "no paths, no rows");

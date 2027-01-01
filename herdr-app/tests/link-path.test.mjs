import assert from "node:assert/strict";
import { linkCandidates } from "../mods/activity/link-path.js";

assert.deepEqual(linkCandidates("docs/a.md"), ["docs/a.md"]);
assert.deepEqual(linkCandidates("docs/a.js:12"), ["docs/a.js:12", "docs/a.js"]);
assert.deepEqual(linkCandidates("docs/a.js:12:3"), ["docs/a.js:12:3", "docs/a.js"]);
assert.deepEqual(linkCandidates("docs/a.js:5-12"), ["docs/a.js:5-12", "docs/a.js"]);
assert.deepEqual(linkCandidates("/tmp/a.html#L5-L12"), ["/tmp/a.html#L5-L12", "/tmp/a.html"]);
assert.deepEqual(linkCandidates("file://host/tmp/%E5%9B%B3.html"), ["/tmp/図.html"]);

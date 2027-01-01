import assert from "node:assert/strict";
import { linkPath } from "../mods/activity/link-path.js";

assert.equal(linkPath("docs/a.html", "/repo"), "/repo/docs/a.html");
assert.equal(linkPath("docs/a.html:12:3", "/repo/"), "/repo/docs/a.html");
assert.equal(linkPath("/tmp/a.html#L5", "/repo"), "/tmp/a.html");
assert.equal(linkPath("~/a.html", "/repo"), "a.html");
assert.equal(linkPath("file://host/tmp/%E5%9B%B3.html", "/repo"), "/tmp/図.html");
assert.equal(linkPath("docs/a.html", null), null);

import { openInEditor, basename } from "./common.js";
import { openExternally, findFile } from "./io.js";
import { linkCandidates } from "./link-path.js";

export async function handleLink({ link, source }) {
  if (link.kind !== "file") return "pass";
  const on = source.machine;
  const path = await findFile(link.path ? [link.path] : linkCandidates(link.raw), source.cwd, on);
  if (!path) return "pass";
  if (/\.html?$/i.test(path)) await openExternally(path, on);
  else openInEditor({ kind: "file", path, root: path.slice(0, path.lastIndexOf("/")), rel: basename(path), on, line: link.line }, source);
  return "handled";
}

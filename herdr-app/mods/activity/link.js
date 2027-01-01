import { openExternally } from "./io.js";
import { linkPath } from "./link-path.js";

export async function handleLink({ link, source }) {
  if (!source.machine || link.kind !== "file") return "pass";
  const path = linkPath(link.raw, source.cwd);
  if (!path) return "pass";
  await openExternally(path, source.machine);
  return "handled";
}

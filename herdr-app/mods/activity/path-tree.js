export function treeRows(paths, closed = new Set()) {
  const folder = () => ({ dirs: new Map(), files: [] });
  const root = folder();
  for (const path of paths) {
    const parts = path.split("/"), name = parts.pop();
    let node = root;
    for (const part of parts) {
      if (!node.dirs.has(part)) node.dirs.set(part, folder());
      node = node.dirs.get(part);
    }
    node.files.push(name);
  }
  const rows = [];
  const walk = (node, prefix, depth) => {
    for (let [name, child] of [...node.dirs].sort(([a], [b]) => a.localeCompare(b))) {
      while (!child.files.length && child.dirs.size === 1) {
        const [[next, only]] = child.dirs;
        name += `/${next}`; child = only;
      }
      const path = prefix + name, open = !closed.has(path);
      rows.push({ path, name, depth, dir: true, open });
      if (open) walk(child, `${path}/`, depth + 1);
    }
    for (const name of node.files.sort((a, b) => a.localeCompare(b))) rows.push({ path: prefix + name, name, depth, dir: false });
  };
  walk(root, "", 0);
  return rows;
}

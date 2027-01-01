export function linkPath(raw, cwd) {
  const uri = /^file:\/\/[^/]*(\/[^?#]*)/i.exec(raw);
  const path = uri ? decodeURIComponent(uri[1]) : raw.replace(/(\.html?)[:#].*$/i, "$1");
  if (path.startsWith("/")) return path;
  if (path.startsWith("~/")) return path.slice(2);
  return cwd ? `${cwd.replace(/\/$/, "")}/${path}` : null;
}

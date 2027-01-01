export function linkCandidates(raw) {
  const uri = /^file:\/\/[^/]*(\/[^?#]*)/i.exec(raw);
  if (uri) return [decodeURIComponent(uri[1])];
  const bare = raw.replace(/(?::\d+(?:-\d+|:\d+)?|#L\d+(?:-L?\d+)?)$/i, "");
  return bare === raw ? [raw] : [raw, bare];
}

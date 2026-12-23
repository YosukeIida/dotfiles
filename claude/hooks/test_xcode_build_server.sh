#!/usr/bin/env bash
set -u
hook="$(cd "$(dirname "$0")" && pwd)/xcode-build-server.sh"
t="$(mktemp -d)"
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/bin" "$t/xcode/A.xcodeproj" "$t/both/A.xcodeproj" "$t/both/A.xcworkspace" "$t/two/A.xcodeproj" "$t/two/B.xcodeproj" "$t/plain" "$t/done/A.xcodeproj"
printf '#!/bin/sh\necho "$@" >buildServer.json\n' >"$t/bin/xcode-build-server"
chmod +x "$t/bin/xcode-build-server"
for r in xcode both two plain done; do git init -q "$t/$r"; done
echo keep >"$t/done/buildServer.json"

fail=0
check() {
  (cd "$t/$1" && PATH="$t/bin:$PATH" bash "$hook") || fail=1
  got=$(cat "$t/$1/buildServer.json" 2>/dev/null)
  [ "$got" = "$2" ] || { echo "NG: $1: '$got' (期待: '$2')"; fail=1; }
}
check xcode "config -project A.xcodeproj"
check both "config -workspace A.xcworkspace"
check two ""
check plain ""
check done "keep"
[ "$fail" = 0 ] && echo ok
exit "$fail"

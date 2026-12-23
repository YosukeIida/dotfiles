#!/usr/bin/env bash
# Xcodeのプロジェクトで最初のセッションを開いたときに，sourcekit-lspが読むbuildServer.jsonを作る
set -u
command -v xcode-build-server >/dev/null 2>&1 || exit 0
root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
cd "$root" || exit 0
[ -e buildServer.json ] && exit 0
shopt -s nullglob
workspaces=(*.xcworkspace)
projects=(*.xcodeproj)
if [ "${#workspaces[@]}" -eq 1 ]; then
  xcode-build-server config -workspace "${workspaces[0]}" >/dev/null 2>&1
elif [ "${#workspaces[@]}" -eq 0 ] && [ "${#projects[@]}" -eq 1 ]; then
  xcode-build-server config -project "${projects[0]}" >/dev/null 2>&1
fi
exit 0

#!/bin/bash
# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Cra: New Window
# @raycast.mode silent
# @raycast.packageName Cra
# Optional parameters:
# @raycast.description Open a new Cra window

set -euo pipefail

if ! pgrep -xq Cra; then
  open -a Cra
  exit 0
fi

osascript -e 'tell application "Cra"' -e 'make new window' -e 'activate' -e 'end tell' >/dev/null

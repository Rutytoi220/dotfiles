#!/usr/bin/env bash
#
# Switch to a workspace by its global id, wherever it lives.
#
#   switch-workspace.sh 1
#
# Each of the three screens has its own workspace, so this focuses the screen
# that owns the workspace and then switches to it.
#
set -uo pipefail

N="${1:-1}"

OWNER=$(hyprctl workspaces -j 2>/dev/null | python3 -c "
import json, sys
want = '$N'
try:
    for w in json.load(sys.stdin):
        if str(w.get('id')) == want:
            print(w.get('monitor', '') or '')
            break
except Exception:
    pass
")

if [[ -n "$OWNER" ]]; then
    hyprctl dispatch "hl.dsp.focus({ monitor = '$OWNER' })" >/dev/null 2>&1
    sleep 0.15
fi

hyprctl dispatch "hl.dsp.focus({ workspace = $N })" >/dev/null 2>&1

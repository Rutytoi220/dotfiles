#!/usr/bin/env bash
#
# The "dashboard": fastfetch (top left), cava (bottom left), btop (right).
#
# The three windows are tiled, not floating.  They live in their own special
# workspace, so they do not disturb the layout of the normal workspace, and
# the Dwindle layout is steered into the wanted shape:
#
#   1. btop is opened first and fills the screen
#   2. fastfetch splits it in two (the screen is wider than tall, so the
#      split is side by side)
#   3. "swapsplit" exchanges the two halves, so fastfetch is on the left
#      and btop on the right
#   4. cava splits the left half again - that half is now taller than it is
#      wide, so the split is top and bottom
#
# The result is fastfetch top left, cava bottom left, btop on the right.
#
# Pressing the shortcut again hides the dashboard; the windows stay in the
# special workspace, so it comes back the same way.
#
set -uo pipefail

SPECIAL="dashboard"

active_workspace_name() {
    # the workspace of the focused window - when the dashboard is open it
    # has the focus, so this tells us whether it is showing
    hyprctl -j activewindow 2>/dev/null | python3 -c '
import json, sys
try:
    print(json.load(sys.stdin).get("workspace", {}).get("name", ""))
except Exception:
    print("")
' 2>/dev/null
}

has_window() {
    hyprctl -j clients 2>/dev/null | python3 -c '
import json, sys
title = sys.argv[1]
try:
    print("yes" if any(c.get("title") == title for c in json.load(sys.stdin)) else "no")
except Exception:
    print("no")
' "$1" 2>/dev/null
}

launch() {
    local title="$1"; shift
    if ! command -v "$1" >/dev/null; then
        hyprctl notify 0 4000 "0xFFFFFFFF" "$title" "$1 is not installed" >/dev/null 2>&1 || true
        return 1
    fi
    # --hold: fastfetch prints its output and exits right away, without it
    # the window would close again before the layout is done
    kitty --hold --title "$title" "$@" &
    return 0
}

# already open -> hide it again
if [[ "$(active_workspace_name)" == "special:$SPECIAL" ]]; then
    hyprctl dispatch "hl.dsp.workspace.toggle_special('$SPECIAL')" >/dev/null 2>&1
    exit 0
fi

# the dashboard has its own workspace, so the tiled windows do not break
# the layout of the workspace the user is working in
hyprctl dispatch "hl.dsp.workspace.toggle_special('$SPECIAL')" >/dev/null 2>&1
sleep 0.5

if [[ "$(has_window btop)" != "yes" ]]; then
    # btop takes the right half ...
    launch "btop" btop
    sleep 1.2

    # ... fastfetch the top left ...
    if command -v fastfetch >/dev/null; then
        launch "fastfetch" fastfetch
    else
        launch "fastfetch" 3dfetch
    fi
    sleep 1.2

    # ... and the swap moves fastfetch in front of btop
    hyprctl dispatch "hl.dsp.layout('swapsplit')" >/dev/null 2>&1
    sleep 0.6

    # cava then splits the left half in two
    launch "cava" cava
fi

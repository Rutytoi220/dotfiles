#!/usr/bin/env bash
#
# Move the focused window to another screen.
#
# Hyprland resolves a directional move through a focal point 1px outside the
# window's edge, so it can only cross to a screen that actually contains that
# point.  The live layout is conditional:
#
#   * eDP-1 + DP-1, no HDMI: eDP-1 horizontal on the left, DP-1 vertical right
#   * HDMI-A-1 connected:    HDMI-A-1 top-left, DP-1 below it, eDP-1 right
#
# In the three-screen arrangement HDMI-A-1 and eDP-1 only partly overlap, so a
# directional move from the top screen can silently do nothing.
#
# So: try Hyprland's own move first (that keeps splitting/moving inside a
# screen working), and if the window did not move at all, ask
# monitor-neighbor.py for the live screen in that direction and move there.
#
#   l = left, r = right, u = up, d = down
#
set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

case "${1:-}" in
    l|r|u|d|h|j|k) ;;
    *) echo "usage: $0 l|r|u|d" >&2; exit 1 ;;
esac

# --- the focused window: address, position, size, monitor -------------------
read -r ADDR AX AY AW AH AMON < <(hyprctl -j activewindow 2>/dev/null | python3 -c '
import json,sys
try:
    w = json.load(sys.stdin)
    at = w.get("at", [0, 0])
    size = w.get("size", [0, 0])
    print(w.get("address", ""), at[0], at[1], size[0], size[1], w.get("monitor", -1))
except Exception:
    print("", 0, 0, 0, 0, -1)
')

[[ -z "$ADDR" ]] && exit 0

# --- 1) let Hyprland do the move (handles moves inside a screen) ------------
case "${1}" in
    l|h) DIR_NAME="left" ;;
    r)   DIR_NAME="right" ;;
    u|k) DIR_NAME="up" ;;
    d|j) DIR_NAME="down" ;;
esac
hyprctl dispatch "hl.dsp.window.move({ direction = '$DIR_NAME' })" >/dev/null 2>&1
sleep 0.3

# --- 2) did that window move? if not, use the live neighbour ----------------
read -r NX NY < <(hyprctl -j clients 2>/dev/null | python3 -c '
import json,sys
addr = sys.argv[1]
try:
    for c in json.load(sys.stdin):
        if c.get("address") == addr:
            at = c.get("at", [0, 0])
            print(at[0], at[1])
            break
    else:
        print(-1, -1)
except Exception:
    print(-1, -1)
' "$ADDR")

if [[ "${NX:-0}" == "${AX:-0}" && "${NY:-0}" == "${AY:-0}" ]]; then
    TARGET=$(python3 "$SCRIPT_DIR/monitor-neighbor.py" \
        "$1" "$AX" "$AY" "$AW" "$AH" "${AMON:--1}" 2>/dev/null || true)
    if [[ -n "$TARGET" ]]; then
        hyprctl dispatch "hl.dsp.window.move({ monitor = '$TARGET' })" >/dev/null 2>&1
    fi
fi

#!/usr/bin/env bash
#
# Teleport the mouse to the bottom-left corner of a monitor.
#
#   * DP-1   when HDMI-A-1 is connected
#   * eDP-1  otherwise (laptop panel only)
#
# Bound to SUPER+M.  Run with --corner to use a different corner:
#   0 = bottom-left (default), 1 = bottom-right, 2 = top-right, 3 = top-left
#
set -euo pipefail

CORNER="${1:-0}"

# --- pick the target monitor -------------------------------------------------
if hyprctl monitors | grep -qE '^Monitor HDMI-A-1 '; then
    TARGET="DP-1"
else
    TARGET="eDP-1"
fi

# --- read its position, pixel size and scale ---------------------------------
# hyprctl monitors prints:
#   Monitor DP-1 (ID 1):
#       1920x1080@60.00000 at 0x1080
#       ...
#       scale: 1
read -r MX MY MW MH MSCALE <<<"$(
    hyprctl monitors | awk -v t="$TARGET" '
        /^Monitor /            { inblock = ($2 == t) }
        inblock && !havepos && / at / {
            n = split($0, a, "at ")
            split(a[2], b, "x")
            x = b[1] + 0; y = b[2] + 0
            havepos = 1
        }
        inblock && !havepos == 0 && $1 ~ /x[0-9]+@/ {
            split($1, r, "@"); split(r[1], res, "x")
            w = res[1] + 0; h = res[2] + 0
        }
        inblock && /^[[:space:]]*scale:/ { s = $2 + 0 }
        END {
            if (!havepos || !w) exit 1
            printf "%d %d %d %d %d\n", x, y, w, h, s
        }'
)"

if [[ -z "${MX:-}" ]]; then
    echo "teleport: monitor $TARGET not found" >&2
    exit 1
fi

# logical size = pixel size / scale
LOGICAL_W=$(( MW / (MSCALE > 0 ? MSCALE : 1) ))
LOGICAL_H=$(( MH / (MSCALE > 0 ? MSCALE : 1) ))

# --- corner coordinates (global logical space) -------------------------------
# The pointer goes to the very corner pixel of the target screen.
# (The bottom row is LOGICAL_H - 1: the screen spans LOGICAL_H rows starting
# at MY, so MY + LOGICAL_H would be one row past the bottom edge.)
case "$CORNER" in
    0) CX=$(( MX ))               ; CY=$(( MY + LOGICAL_H - 1 )) ;;  # bottom-left
    1) CX=$(( MX + LOGICAL_W - 1 )) ; CY=$(( MY + LOGICAL_H - 1 )) ;;  # bottom-right
    2) CX=$(( MX + LOGICAL_W - 1 )) ; CY=$(( MY ))               ;;  # top-right
    3) CX=$(( MX ))               ; CY=$(( MY ))               ;;  # top-left
    *) echo "teleport: corner must be 0-3" >&2 ; exit 1 ;;
esac

hyprctl dispatch "hl.dsp.cursor.move({ x = $CX, y = $CY })"

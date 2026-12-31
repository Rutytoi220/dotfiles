#!/usr/bin/env bash
#
# Screenshots.
#   screenshot.sh window   -> the focused window
#   screenshot.sh screen   -> the focused output
#   screenshot.sh region   -> drag a rectangle with slurp
#
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUTDIR="$HOME/Pictures/Screenshots"
mkdir -p "$OUTDIR"
BASE_NAME="$(date +"Screenshot_%Y-%m-%d_%H:%M:%S")"
OUT="$OUTDIR/${BASE_NAME}.png"
if [[ -e "$OUT" ]]; then
    n=2
    while [[ -e "$OUTDIR/${BASE_NAME}_${n}.png" ]]; do
        ((n++))
    done
    OUT="$OUTDIR/${BASE_NAME}_${n}.png"
fi
MODE="${1:-screen}"

notify() {
    if [[ -n "${OUT:-}" && -f "$OUT" ]]; then
        notify-send -a "Screenshot" -t 3000 "Screenshot saved" "${OUT/#$HOME/\~}" >/dev/null 2>&1 &
    else
        notify-send -a "Screenshot" -t 3000 "Screenshot" "$1" >/dev/null 2>&1 &
    fi
}

# every screenshot also lands on the clipboard (non-blocking)
copy_to_clipboard() {
    local img="$1"
    (wl-copy --type image/png < "$img" 2>/dev/null || python3 "$SCRIPT_DIR/clipboard-image.py" "$img" >/dev/null 2>&1) &
    disown 2>/dev/null || true
}

case "$MODE" in
    window)
        # grim wants the window's logical geometry: "X,Y WxH"
        GEOM=$(hyprctl -j activewindow 2>/dev/null | python3 -c '
import json,sys
try:
    w = json.load(sys.stdin)
    at, size = w["at"], w["size"]
    print(f"{at[0]},{at[1]} {size[0]}x{size[1]}")
except Exception:
    pass
')
        if [[ -z "${GEOM:-}" ]]; then
            notify "no focused window"
            exit 1
        fi
        grim -g "$GEOM" "$OUT" || { notify "grim failed"; exit 1; }
        ;;
    screen)
        MON=$(python3 -c '
import subprocess, json

def get_screen():
    try:
        monitors = json.loads(subprocess.check_output(["hyprctl", "-j", "monitors"], stderr=subprocess.DEVNULL))
    except Exception:
        monitors = []

    # 1. Try to find the monitor of the currently focused window
    try:
        win = json.loads(subprocess.check_output(["hyprctl", "-j", "activewindow"], stderr=subprocess.DEVNULL))
        if win and (win.get("address") or win.get("title")) and win.get("address") != "0x0":
            wmon = win.get("monitor")
            for m in monitors:
                if wmon is not None and (m.get("id") == wmon or m.get("name") == wmon):
                    return m.get("name")
            # Geometric check using window coordinates
            wat = win.get("at")
            if wat and len(wat) == 2:
                for m in monitors:
                    if (m.get("x", 0) <= wat[0] < m.get("x", 0) + m.get("width", 0) and
                        m.get("y", 0) <= wat[1] < m.get("y", 0) + m.get("height", 0)):
                        return m.get("name")
    except Exception:
        pass

    # 2. Try activeworkspace
    try:
        ws = json.loads(subprocess.check_output(["hyprctl", "-j", "activeworkspace"], stderr=subprocess.DEVNULL))
        if ws:
            ws_mon = ws.get("monitor")
            ws_mon_id = ws.get("monitorID")
            for m in monitors:
                if ws_mon and (m.get("name") == ws_mon or m.get("id") == ws_mon):
                    return m.get("name")
                if ws_mon_id is not None and m.get("id") == ws_mon_id:
                    return m.get("name")
    except Exception:
        pass

    # 3. Fallback to monitor where cursor is
    for m in monitors:
        if m.get("focused"):
            return m.get("name")

    # 4. Fallback to first available monitor
    if monitors:
        return monitors[0].get("name")
    return None

mon = get_screen()
if mon:
    print(mon)
')
        if [[ -z "${MON:-}" ]]; then
            notify "no focused output"
            exit 1
        fi
        grim -o "$MON" "$OUT" || { notify "grim failed"; exit 1; }
        ;;
    region)
        GEOM=$("$SCRIPT_DIR/region-select.py") || exit 0
        [ -z "$GEOM" ] && exit 0
        grim -g "$GEOM" "$OUT" || { notify "grim failed"; exit 1; }
        ;;
    *)
        echo "usage: $0 window|screen|region" >&2
        exit 1
        ;;
esac

notify "Screenshot saved as ${OUT/#$HOME/\~}"
copy_to_clipboard "$OUT"
echo "$OUT"

#!/usr/bin/env bash
#
# Keep the wallpaper in sync with the monitor layout.
#
# hypr-wallpaperd creates one layer surface per output, but it does not
# notice when an output is unplugged or plugged back in - the stale surface
# stays around and a strip of the old wallpaper ends up at the top of the
# screen.  Restarting the daemon whenever the layout changes fixes both: the
# old surfaces die with the process and fresh ones are created for the
# outputs that are actually there.
#
# The watcher is also what brings the wallpaper back after a reboot: it is
# started by wallpaper-autostart.sh, which only knows which image was used.
#
set -uo pipefail

CACHE="${XDG_CACHE_HOME:-$HOME}/.cache/hypr-wallpapers"
CURRENT="$CACHE/current"
DAEMON="$HOME/.local/bin/hypr-wallpaperd"

mkdir -p "$CACHE"

running() {
    pgrep -x hypr-wallpaperd >/dev/null 2>&1
}

start_daemon() {
    local img="$1"
    local no_fade="${2:-}"
    [[ -n "$img" && -f "$img" ]] || return 0
    if [[ "$no_fade" == "--no-fade" ]]; then
        setsid "$DAEMON" "$img" --no-fade >/dev/null 2>&1 &
    else
        setsid "$DAEMON" "$img" >/dev/null 2>&1 &
    fi
    sleep 0.2
}

stop_daemon() {
    pkill -x hypr-wallpaperd 2>/dev/null
    sleep 0.1
}

restart_daemon() {
    stop_daemon
    start_daemon "$1" "${2:-}"
}

[[ -x "$DAEMON" ]] || exit 0

# the image the daemon is currently showing
IMG=""
[[ -f "$CURRENT" ]] && IMG="$(head -1 "$CURRENT" 2>/dev/null)"
[[ -n "$IMG" && -f "$IMG" ]] || IMG=""

LAST=""
while true; do
    SIG=$(hyprctl monitors -j 2>/dev/null | python3 -c '
import json, sys
try:
    ms = json.load(sys.stdin)
    print("|".join(sorted("%s:%sx%s@%s,%s" % (m.get("name"), m.get("width"), m.get("height"), m.get("x"), m.get("y")) for m in ms)))
except Exception:
    print("")
' 2>/dev/null)

    if [[ -n "$SIG" && "$SIG" != "$LAST" ]]; then
        # The layout changed: the surfaces of the daemon are stale, so it is
        # restarted. Only restart if this is an actual change after startup.
        if [[ -n "$LAST" ]]; then
            restart_daemon "$IMG" "--no-fade"
        fi
        LAST="$SIG"
    fi

    # pick up a wallpaper the user changed in the meantime
    NEW=""
    [[ -f "$CURRENT" ]] && NEW="$(head -1 "$CURRENT" 2>/dev/null)"
    if [[ -n "$NEW" && "$NEW" != "$IMG" && -f "$NEW" ]]; then
        IMG="$NEW"
        restart_daemon "$IMG"
    fi

    # the wallpaper has to be there - after a reboot, or when the daemon died
    if ! running; then
        start_daemon "$IMG" "--no-fade"
    fi

    sleep 2
done

#!/usr/bin/env bash
#
# Restore the wallpaper that was set before the last reboot.
#
# The path is kept in ~/.cache/hypr-wallpapers/current (written by
# hypr-wallpaperd), because $XDG_RUNTIME_DIR is wiped on reboot.
#
# The daemon is started through wallpaper-watch.sh, which restarts it whenever
# the monitor layout changes - hypr-wallpaperd does not notice outputs being
# plugged in or out on its own, and the stale surface leaves a strip of the
# old wallpaper at the top of the screen.
#
set -uo pipefail

CURRENT="${XDG_CACHE_HOME:-$HOME}/.cache/hypr-wallpapers/current"
WATCH="$HOME/.config/hypr/scripts/wallpaper-watch.sh"

[[ -f "$CURRENT" ]] || exit 0
[[ -x "$WATCH" ]] || exit 0

IMG=$(head -1 "$CURRENT" 2>/dev/null)
[[ -n "$IMG" && -f "$IMG" ]] || exit 0

# Start hypr-wallpaperd immediately with --no-fade so the wallpaper appears
# instantly on the first frame rather than fading in over the default canvas
DAEMON="$HOME/.local/bin/hypr-wallpaperd"
if [[ -x "$DAEMON" ]] && ! pgrep -x hypr-wallpaperd >/dev/null 2>&1; then
    setsid "$DAEMON" "$IMG" --no-fade >/dev/null 2>&1 &
fi

setsid "$WATCH" >/dev/null 2>&1 &

#!/usr/bin/env bash
#
# Keep one cliphist watcher alive for the session.
#
# cliphist reads the clipboard item on stdin; wl-paste runs this command every
# time the selection changes.  The guard makes exec-once idempotent if
# Hyprland is reloaded or the script is started by hand.
#
set -uo pipefail

CLIPHIST="$HOME/.local/bin/cliphist"

[[ -x "$CLIPHIST" ]] || exit 1

for pid in $(pgrep -x wl-paste 2>/dev/null); do
    cmd=$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null || true)
    if [[ "$cmd" == *"--watch"* && "$cmd" == *"cliphist store"* ]]; then
        exit 0
    fi
done

# The history contains anything that was copied, so keep it private.
umask 077
mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}/cliphist"
chmod 700 "${XDG_CACHE_HOME:-$HOME/.cache}/cliphist" 2>/dev/null || true

exec wl-paste --watch "$CLIPHIST" store

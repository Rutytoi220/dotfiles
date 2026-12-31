#!/usr/bin/env bash
# Clock for the waybar.
#
# It follows the system preference (org.gnome.desktop.interface clock-format),
# so the bar is always in the same format as the rest of the desktop.  The
# script loops on its own - waybar reads the time off stdout once a second.
#
# Clicking the clock (see config.jsonc) toggles the system setting between
# 12h and 24h, and the bar follows on the next tick.
set -uo pipefail

# the tooltip
date +"%A, %B %d, %Y" >&2

while true; do
    FMT=$(gsettings get org.gnome.desktop.interface clock-format 2>/dev/null | tr -d "'\"" )
    if [[ "$FMT" == "24h" ]]; then
        date +"%H:%M"
    else
        date +"%I:%M %p"
    fi
    sleep 1
done

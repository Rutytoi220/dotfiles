#!/usr/bin/env bash
#
# Switch the power profile depending on whether the laptop is plugged in.
#
#   plugged in  -> balanced
#   on battery  -> power-saver
#
# Runs as a user service (power-profiles-daemon allows a user in the wheel
# group to switch the profile through polkit, so no root is needed).
#
set -uo pipefail

while true; do
    ONLINE=0
    for f in /sys/class/power_supply/*/online; do
        [ -r "$f" ] || continue
        [ "$(cat "$f" 2>/dev/null)" = "1" ] && ONLINE=1 && break
    done

    if [ "$ONLINE" = "1" ]; then
        powerprofilesctl set balanced >/dev/null 2>&1
    else
        powerprofilesctl set power-saver >/dev/null 2>&1
    fi

    sleep 30
done

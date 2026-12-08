#!/usr/bin/env bash
# Battery percentage, drawn *inside* a battery outline.
set -uo pipefail

BAT=""
for d in /sys/class/power_supply/*/; do
    [ -f "${d}type" ] || continue
    if [ "$(cat "${d}type" 2>/dev/null)" = "Battery" ]; then
        BAT="$d"
        break
    fi
done

[ -z "$BAT" ] && exit 0

CAP=$(cat "${BAT}capacity" 2>/dev/null || echo "")
STATUS=$(cat "${BAT}status" 2>/dev/null || echo "Unknown")
[ -z "$CAP" ] && exit 0

BOLT=$(printf '%b' '\uf0e7')

if [ "$STATUS" = "Charging" ]; then
    TEXT="$BOLT $CAP"
    CLASS="charging"
elif [ "$STATUS" = "Full" ]; then
    TEXT="$CAP"
    CLASS="full"
elif [ "$CAP" -le 20 ]; then
    TEXT="$CAP"
    CLASS="warning"
else
    TEXT="$CAP"
    CLASS="discharging"
fi

TOOLTIP="Battery ${CAP}% - ${STATUS}"

printf '{"text": "%s", "tooltip": "%s", "class": "%s"}\n' "$TEXT" "$TOOLTIP" "$CLASS"

#!/usr/bin/env bash
# Notification indicator for the waybar: a bell, plus the number of pending
# notifications when there are any.
#
# Works with mako (the current daemon) and falls back to dunst.
set -uo pipefail

BELL=$(printf '%b' '\uf0f3')
ICON_FONT='JetBrainsMono Nerd Font Mono 16'

COUNT=""
if command -v makoctl >/dev/null; then
    COUNT=$(makoctl list -j 2>/dev/null | python3 -c '
import json, sys
try:
    print(len(json.load(sys.stdin)))
except Exception:
    print(0)
')
elif command -v dunstctl >/dev/null; then
    COUNT=$(dunstctl count displayed 2>/dev/null | grep -oE '^[0-9]+' | head -1)
fi

COUNT="${COUNT:-0}"

if [ "$COUNT" -gt 0 ]; then
    printf '<span font="%s">%s</span>&nbsp;%s' "$ICON_FONT" "$BELL" "$COUNT"
else
    printf '<span font="%s">%s</span>' "$ICON_FONT" "$BELL"
fi

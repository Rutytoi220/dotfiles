#!/usr/bin/env bash
set -euo pipefail

THEME="$HOME/.config/hypr/scripts/wofi-theme.css"

SELECTED=$(hyprctl clients -j 2>/dev/null | jq -r '
  .[] | select((.title != "" or .class != "") and .mapped == true) |
  "[WS: \(.workspace.name)] \(.class) — \(.title) [addr:\(.address)]"
' | wofi --dmenu --prompt "Jump to window..." --style="$THEME" --normal-window --location center)

if [[ -n "${SELECTED:-}" ]]; then
  ADDR=$(echo "$SELECTED" | grep -o '0x[0-9a-fA-F]\+')
  if [[ -n "${ADDR:-}" ]]; then
    hyprctl dispatch focuswindow "address:$ADDR"
  fi
fi

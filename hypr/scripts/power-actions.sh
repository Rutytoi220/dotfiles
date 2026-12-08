#!/usr/bin/env bash
#
# Meta+Escape: choose between shutting down, rebooting and suspending.
#
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
THEME="$SCRIPT_DIR/wofi-theme.css"

CHOICE=$(printf '%s\n' "Shutdown" "Reboot" "Suspend (sleep)" "Cancel" | wofi --dmenu --normal-window --hide-search \
    --style="$THEME" --prompt="Power" --title="Power" --lines 6 --location center 2>/dev/null)

case "$CHOICE" in
    "Shutdown")        systemctl poweroff ;;
    "Reboot")          systemctl reboot ;;
    "Suspend (sleep)") systemctl suspend ;;
    *)                 exit 0 ;;
esac

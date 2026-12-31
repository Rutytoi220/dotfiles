#!/usr/bin/env bash
#
# Meta+Escape (and Hyper+P -> Power menu): Clean rofi power menu.
#
set -uo pipefail

THEME="$HOME/.config/rofi/menu.rasi"

ic()  { printf "<span color='#cba6f7'>%s</span>  " "$1"; }
dim() { printf "<span color='#8c92b0' size='9000'>  %s</span>" "$1"; }

IDX=$(printf '%s\n' \
    "<span color='#f38ba8'>⏻</span>  Shutdown$(dim "power off")" \
    "$(ic '󰜉')Restart$(dim "reboot system")" \
    "$(ic '󰤄')Sleep$(dim "suspend")" \
    "$(ic '󰌾')Lock$(dim "hyprlock")" \
    "$(ic '󰗼')Cancel" \
    | rofi -dmenu -markup-rows -i -format i \
        -theme "$THEME" \
        -p "⏻ Power" \
        -theme-str 'window { width: 340px; } entry { placeholder: "Choose action…"; } listview { lines: 5; }' \
        2>/dev/null)

case "$IDX" in
    0) systemctl poweroff ;;
    1) systemctl reboot ;;
    2) systemctl suspend ;;
    3) hyprlock ;;
    *) exit 0 ;;
esac

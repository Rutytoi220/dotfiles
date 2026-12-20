#!/usr/bin/env bash
#
# Meta+Escape (and Hyper+P -> Power menu): Clean rofi power menu.
#
set -uo pipefail

THEME="$HOME/.config/rofi/menu.rasi"

ic()  { printf "<span color='#cba6f7'>%s</span>  " "$1"; }
dim() { printf "<span color='#8c92b0' size='9000'>  %s</span>" "$1"; }

IDX=$(printf '%s\n' \
    "$(ic '󰌾')Lock$(dim "hyprlock")" \
    "$(ic '󰤄')Suspend$(dim "sleep")" \
    "$(ic '󰜉')Reboot$(dim "restart system")" \
    "<span color='#f38ba8'>⏻</span>  Shutdown$(dim "power off")" \
    "$(ic '󰗼')Cancel" \
    | rofi -dmenu -markup-rows -i -format i \
        -theme "$THEME" \
        -p "⏻ Power" \
        -theme-str 'window { width: 340px; } entry { placeholder: "Choose action…"; } listview { lines: 5; }' \
        2>/dev/null)

case "$IDX" in
    0) hyprlock ;;
    1) systemctl suspend ;;
    2) systemctl reboot ;;
    3) systemctl poweroff ;;
    *) exit 0 ;;
esac

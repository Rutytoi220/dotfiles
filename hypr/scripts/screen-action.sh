#!/usr/bin/env bash
#
# Screen helpers.
#
#   screen-action.sh focus <n>   focus screen n
#   screen-action.sh move  <n>   move the focused window to screen n
#
# The screens are numbered like the workspace strips:
#   1 = HDMI-A-1 (workspaces 1-5)
#   2 = eDP-1    (workspaces 6-10)
#   3 = DP-1     (workspaces 11-15)
#
set -uo pipefail

ACTION="${1:-focus}"
N="${2:-1}"

# --- resolve screen n to a monitor name --------------------------------------
MON=$(python3 -c "
import json, subprocess
screens = ['HDMI-A-1', 'eDP-1', 'DP-1']
want = int('$N')
try:
    ms = json.loads(subprocess.run(['hyprctl', '-j', 'monitors'], capture_output=True, text=True).stdout)
    names = {m.get('name') for m in ms}
    if 1 <= want <= len(screens) and screens[want - 1] in names:
        print(screens[want - 1])
    else:
        ms.sort(key=lambda m: m.get('id', 0))
        if 1 <= want <= len(ms):
            print(ms[want - 1].get('name', ''))
except Exception:
    pass
")

[[ -z "$MON" ]] && exit 1

case "$ACTION" in
    focus) hyprctl dispatch "hl.dsp.focus({ monitor = '$MON' })" >/dev/null 2>&1 ;;
    move)  hyprctl dispatch "hl.dsp.window.move({ monitor = '$MON' })" >/dev/null 2>&1 ;;
    *) echo "usage: $0 focus|move <n>" >&2; exit 1 ;;
esac

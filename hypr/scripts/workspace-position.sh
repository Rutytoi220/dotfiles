#!/usr/bin/env bash
#
# Switch to (or move the focused window to) workspace n + (s-1)*5 on the
# current screen, where:
#   n = the number pressed with the meta key (1..5)
#   s = screen number: 1=HDMI-A-1, 2=eDP-1, 3=DP-1
#
#   workspace-position.sh <n>          switch to it
#   workspace-position.sh <n> move     move the focused window there
#
# So on every screen, meta+1..5 always stays on that screen:
#
#   HDMI-A-1 (s=1):  meta+4 -> workspace 4  (= 4 + 0)
#   EDP-1   (s=2):  meta+4 -> workspace 9  (= 4 + 5)
#   DP-1    (s=3):  meta+4 -> workspace 14 (= 4 + 10)
#
# Before switching, the target workspace is brought to the screen you are
# looking at (it may have drifted to another monitor), so you can always come
# back with the same key.
#
set -uo pipefail

# Screen order determines s: index 0 -> s=1, index 1 -> s=2, index 2 -> s=3
SCREENS=(HDMI-A-1 eDP-1 DP-1)
PER_SCREEN=5

N="${1:-1}"
ACTION="${2:-switch}"

# --- the screen we are on, and its index s-1 --------------------------------
read -r MON INDEX < <(python3 -c '
import json, subprocess
ms = json.loads(subprocess.run(["hyprctl", "-j", "monitors"], capture_output=True, text=True).stdout)
# Prefer the focused monitor (= the screen you are looking at).
name = next((m.get("name", "") for m in ms if m.get("focused")), "")
if not name:
    # Fall back to the active window monitor.
    w = json.loads(subprocess.run(["hyprctl", "-j", "activewindow"], capture_output=True, text=True).stdout)
    if isinstance(w, dict) and w.get("monitor") is not None:
        mid = w.get("monitor")
        name = next((m.get("name", "") for m in ms if m.get("id") == mid), "")
print(name, 0)
')
for i in "${!SCREENS[@]}"; do
    if [[ "${SCREENS[$i]}" == "$MON" ]]; then
        INDEX=$i
        break
    fi
done

WS=$(( N + PER_SCREEN * INDEX ))

# --- bring the target workspace to the screen we are on ---------------------
WS_MON=$(python3 -c "
import json, subprocess
try:
    ws = json.loads(subprocess.run(['hyprctl', '-j', 'workspaces'], capture_output=True, text=True).stdout)
    ms = json.loads(subprocess.run(['hyprctl', '-j', 'monitors'], capture_output=True, text=True).stdout)
    known = [m.get('name') for m in ms]
    w = next((x for x in ws if str(x.get('id')) == '$WS'), None)
    if w and w.get('monitor') and w.get('monitor') != '$MON' and w.get('monitor') in known:
        print(w['monitor'])
except Exception:
    pass
")

if [[ -n "$WS_MON" ]]; then
    hyprctl dispatch "hl.dsp.workspace.move({ workspace = $WS, monitor = '$MON' })" >/dev/null 2>&1
    sleep 0.15
fi

case "$ACTION" in
    move)
        hyprctl dispatch "hl.dsp.window.move({ workspace = $WS })" >/dev/null 2>&1
        hyprctl dispatch "hl.dsp.focus({ workspace = $WS })" >/dev/null 2>&1
        ;;
    *)    hyprctl dispatch "hl.dsp.focus({ workspace = $WS })" >/dev/null 2>&1 ;;
esac

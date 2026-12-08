#!/usr/bin/env bash
#
# A menu for the things Hyprland itself does not expose: screen brightness,
# per-output brightness and resolution, wifi, bluetooth and power profiles.
#
# Built with wofi (a GTK app) - whiptail would need a terminal, which is why
# this did nothing when it was started from a keybind.
#
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

notify() { hyprctl notify 0 4000 "0xFFFFFFFF" "${1:-}" "${2:-}" >/dev/null 2>&1 || true; }

# the output the focused window is on
FOCUSED_MON=$(hyprctl -j activewindow 2>/dev/null | python3 -c '
import json, subprocess
try:
    w = json.load(sys.stdin)
    mid = w.get("monitor")
    ms = json.loads(subprocess.run(["hyprctl", "-j", "monitors"], capture_output=True, text=True).stdout)
    print(next((m["name"] for m in ms if m.get("id") == mid), ""))
except Exception:
    print("")
')

THEME="$SCRIPT_DIR/wofi-theme.css"

# wofi menu: returns the chosen line
menu() {
    local title="$1" prompt="$2"; shift 2
    local lines=()
    for e in "$@"; do lines+=("$e"); done
    printf '%s\n' "${lines[@]}" | wofi --dmenu --normal-window --hide-search \
        --style="$THEME" --prompt="$prompt" --title="$title" --lines 8 \
        --location center 2>/dev/null
}

# wofi text input
ask() {
    # wofi has no way to pre-fill the search box, so the current value goes
    # into the prompt
    local prompt="$1"
    [[ -n "${3:-}" ]] && prompt="$prompt (currently $3)"
    wofi --dmenu --normal-window --style="$THEME" --prompt="$prompt" --title="$2" 2>/dev/null
}

CHOICE=$(menu "Power & Display" "What do you want to change?" \
    "Screen brightness"            "Backlight of the panel" \
    "Output settings"              "Brightness / resolution of ${FOCUSED_MON:-this output}" \
    "WiFi"                         "Wireless networks" \
    "Bluetooth"                    "Pair and connect devices" \
    "Power profile"                "eco / balanced / performance")

case "$CHOICE" in
    "Screen brightness")
        if ! command -v brightnessctl >/dev/null; then
            notify "brightnessctl missing" "sudo pacman -S brightnessctl"
            exit 1
        fi
        CUR=$(brightnessctl get 2>/dev/null | sed 's/[^0-9.]//g')
        NEW=$(ask "brightness (0-100):" "Screen brightness" "$CUR")
        [[ "$NEW" =~ ^[0-9]+$ ]] && brightnessctl set "$NEW" >/dev/null 2>&1
        ;;
    "Output settings")
        SUB=$(menu "Output: ${FOCUSED_MON}" "What about it?" \
            "SDR brightness"      "How bright the output is" \
            "Resolution / rate"    "Pick a mode for this output")
        case "$SUB" in
            "SDR brightness")
                CUR=$(hyprctl getoption "monitorv2[$FOCUSED_MON]:sdrbrightness" 2>/dev/null | head -1 | sed 's/^float: //')
                NEW=$(ask "sdrbrightness (1.0 = normal):" "SDR brightness" "$CUR")
                [[ -n "$NEW" ]] && hyprctl eval "hl.monitor({ output = '$FOCUSED_MON', sdrbrightness = $NEW })" >/dev/null 2>&1
                ;;
            "Resolution / rate")
                MODES=$(hyprctl monitors 2>/dev/null | awk -v m="$FOCUSED_MON" '
                    $1 == "Monitor" { inb = ($2 == m) }
                    inb && /availableModes:/ { sub(/.*availableModes: /, ""); print; exit }')
                ARGS=()
                for mo in $MODES; do ARGS+=("$mo"); done
                NEW=$(menu "Resolution" "Available modes:" "${ARGS[@]}")
                [[ -n "$NEW" ]] && hyprctl eval "hl.monitor({ output = '$FOCUSED_MON', mode = '$NEW' })" >/dev/null 2>&1
                ;;
        esac
        ;;
    "WiFi")
        if ! command -v nmcli >/dev/null; then
            notify "nmcli missing" "sudo pacman -S networkmanager"
            exit 1
        fi
        DEV=$(nmcli -t -f DEVICE,TYPE,STATE device 2>/dev/null | awk -F: '$2 == "wifi" {print $1; exit}')
        STATE=$(nmcli -t -f DEVICE,TYPE,STATE device 2>/dev/null | awk -F: -v d="$DEV" '$1 == d && $2 == "wifi" {print $3; exit}')
        if [[ "${STATE:-}" != "connected" ]]; then
            # "SSID:SECURITY" per line (nmcli terse mode separates with ':')
            NETS=$(nmcli -t -f SSID,SECURITY device wifi list 2>/dev/null | grep -v '^:' | grep -v '^--' | sort -u)
            ARGS=()
            while IFS= read -r line; do
                [ -z "$line" ] && continue
                ARGS+=("${line%%:*}")          # label
                ARGS+=("${line#*:}")           # description
            done <<< "$NETS"
            NEW=$(menu "WiFi" "Pick a network:" "${ARGS[@]}")
            [[ -z "$NEW" ]] && exit 0

            SSID="$NEW"
            SEC=$(echo "$NETS" | awk -F: -v s="$SSID" '$1 == s {print $2; exit}')

            if [[ -n "$SEC" && "$SEC" != "--" && "$SEC" != "none" ]]; then
                # secured network: ask for the password in a dialog
                PASS=$(python3 "$SCRIPT_DIR/ask-password.py" "WiFi password for $SSID" 2>/dev/null)
                if [[ -z "$PASS" ]]; then
                    notify "WiFi" "cancelled"
                    exit 0
                fi
                if nmcli device wifi connect "$SSID" ifname "$DEV" password "$PASS" >/dev/null 2>&1; then
                    notify "WiFi" "connected to $SSID"
                else
                    notify "WiFi" "wrong password?"
                fi
            else
                nmcli device wifi connect "$SSID" ifname "$DEV" >/dev/null 2>&1
                notify "WiFi" "connected to $SSID"
            fi
        else
            nmcli device wifi disconnect "$DEV" >/dev/null 2>&1
            notify "wifi" "disconnected"
        fi
        ;;
    "Bluetooth")
        # the device menu: connect, disconnect, pair, toggle the radio
        "$SCRIPT_DIR/bluetooth-menu.sh"
        ;;
    "Power profile")
        if ! command -v powerprofilesctl >/dev/null; then
            notify "power-profiles-daemon missing" "sudo pacman -S power-profiles-daemon"
            exit 1
        fi
        # TLP takes over the power profile (it is the one that knows about the
        # charger), so the daemon is usually not running any more
        if ! powerprofilesctl list >/dev/null 2>&1; then
            CUR=$(cat /sys/class/power_supply/*/online 2>/dev/null | head -1)
            if [[ "$CUR" == "1" ]]; then
                notify "Power" "TLP is managing the profile - on mains power"
            else
                notify "Power" "TLP is managing the profile - on battery"
            fi
            exit 0
        fi
        CUR=$(powerprofilesctl get 2>/dev/null)
        NEW=$(menu "Power profile" "current: $CUR" "power-saver  (eco)" "balanced  (normal)" "performance")
        [[ -n "$NEW" ]] && powerprofilesctl set "$NEW" >/dev/null 2>&1
        ;;
esac

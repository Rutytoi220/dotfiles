#!/usr/bin/env bash
#
# Hyper+P: Clean rofi control menu for brightness, display, Wi-Fi, Bluetooth,
# and power profiles.
#
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
THEME="$HOME/.config/rofi/menu.rasi"

notify() { hyprctl notify 0 4000 "0xFFcba6f7" "${1:-Control}" "${2:-}" >/dev/null 2>&1 || true; }

# Escape text for Pango markup
esc() {
    local s="${1:-}"
    s="${s//&/&amp;}"
    s="${s//</&lt;}"
    s="${s//>/&gt;}"
    printf '%s' "$s"
}

# Focused monitor name
FOCUSED_MON=$(hyprctl -j activewindow 2>/dev/null | python3 -c '
import json, subprocess, sys
try:
    w = json.load(sys.stdin)
    mid = w.get("monitor")
    ms = json.loads(subprocess.run(["hyprctl", "-j", "monitors"], capture_output=True, text=True).stdout)
    print(next((m["name"] for m in ms if m.get("id") == mid), ""))
except Exception:
    print("")
')
[[ -z "$FOCUSED_MON" ]] && FOCUSED_MON=$(hyprctl -j monitors 2>/dev/null | python3 -c '
import json, sys
try:
    ms = json.load(sys.stdin)
    print(next((m["name"] for m in ms if m.get("focused")), ms[0]["name"] if ms else ""))
except Exception:
    print("")
')

# rofi menu returning selected 0-based index (or empty on cancel)
menu_idx() {
    local prompt="$1" _unused="$2" lines="$3"; shift 3
    printf '%s\n' "$@" | rofi -dmenu -markup-rows -format i \
        -theme "$THEME" \
        -p "$prompt" \
        -theme-str "listview { lines: $lines; }" \
        2>/dev/null
}

# rofi text input returning raw typed string (restores normal typing keys)
ask_val() {
    local prompt="$1" placeholder="$2"
    rofi -dmenu -theme "$THEME" \
        -p "$prompt" \
        -kb-row-down "Down" \
        -kb-row-up "Up" \
        -kb-accept-entry "Return,KP_Enter" \
        -kb-cancel "Escape" \
        -theme-str "inputbar { children: [ prompt, entry ]; } entry { placeholder: \"$placeholder\"; } listview { lines: 0; }" \
        2>/dev/null
}

# Live status hints
BRIGHT_HINT=""
if command -v brightnessctl >/dev/null; then
    B_PCT=$(brightnessctl -m 2>/dev/null | awk -F, '{print $4}')
    [[ -n "$B_PCT" ]] && BRIGHT_HINT="$B_PCT"
fi

WIFI_HINT="off"
WIFI_DEV=""
if command -v nmcli >/dev/null; then
    WIFI_DEV=$(nmcli -t -f DEVICE,TYPE device 2>/dev/null | awk -F: '$2 == "wifi" {print $1; exit}')
    if [[ -n "$WIFI_DEV" ]]; then
        WIFI_SSID=$(nmcli -t -f ACTIVE,SSID device wifi list ifname "$WIFI_DEV" --rescan no 2>/dev/null | awk -F: '$1 == "yes" {sub(/^yes:/, ""); print; exit}')
        WIFI_STATE=$(nmcli -t -f DEVICE,STATE device 2>/dev/null | awk -F: -v d="$WIFI_DEV" '$1 == d {print $2; exit}')
        if [[ -n "$WIFI_SSID" ]]; then
            WIFI_HINT="$WIFI_SSID"
        elif [[ "$WIFI_STATE" == "disconnected" ]]; then
            WIFI_HINT="disconnected"
        fi
    fi
fi

BT_HINT="off"
if command -v bluetoothctl >/dev/null; then
    BT_PWR=$(timeout 1 bluetoothctl show 2>/dev/null | awk '/Powered:/ {print $2; exit}')
    if [[ "$BT_PWR" == "yes" ]]; then
        BT_CONN=$(timeout 1 bluetoothctl devices Connected 2>/dev/null | wc -l)
        if [[ "$BT_CONN" -gt 0 ]]; then
            BT_HINT="${BT_CONN} connected"
        else
            BT_HINT="on"
        fi
    elif [[ -z "$BT_PWR" ]]; then
        BT_HINT="unavailable"
    fi
fi

PROF_HINT="auto"
if command -v powerprofilesctl >/dev/null && powerprofilesctl list >/dev/null 2>&1; then
    PROF_HINT=$(powerprofilesctl get 2>/dev/null || echo "auto")
elif [[ -f /sys/class/power_supply/AC/online ]]; then
    [[ "$(cat /sys/class/power_supply/AC/online)" == "1" ]] && PROF_HINT="TLP · AC" || PROF_HINT="TLP · Battery"
fi

dim() { printf "<span color='#8c92b0' size='9000'>  %s</span>" "$(esc "$1")"; }
ic()  { printf "<span color='#cba6f7'>%s</span>  " "$1"; }

IDX=$(menu_idx "󰒓 Control" "Pick an action…" 6 \
    "$(ic '󰃠')Screen brightness$(dim "${BRIGHT_HINT:-panel backlight}")" \
    "$(ic '󰍹')Display settings$(dim "${FOCUSED_MON:-focused output}")" \
    "$(ic '󰤨')Wi-Fi$(dim "$WIFI_HINT")" \
    "$(ic '󰂯')Bluetooth$(dim "$BT_HINT")" \
    "$(ic '󰓅')Power profile$(dim "$PROF_HINT")" \
    "$(ic '⏻')Power menu$(dim "shutdown · reboot · sleep")")

[[ -z "$IDX" ]] && exit 0

case "$IDX" in
    0)  # Screen brightness
        if ! command -v brightnessctl >/dev/null; then
            notify "brightnessctl missing" "sudo pacman -S brightnessctl"
            exit 1
        fi
        P_IDX=$(menu_idx "󰃠 Brightness" "Current: ${BRIGHT_HINT:-?}" 6 \
            "$(ic '󰃠')100%$(dim "full")" \
            "$(ic '󰃟')75%$(dim "bright")" \
            "$(ic '󰃟')50%$(dim "balanced")" \
            "$(ic '󰃞')25%$(dim "dim")" \
            "$(ic '󰃞')10%$(dim "night")" \
            "$(ic '󰏫')Custom…$(dim "type 0–100")")
        case "$P_IDX" in
            0) brightnessctl set 100% >/dev/null 2>&1 ;;
            1) brightnessctl set 75% >/dev/null 2>&1 ;;
            2) brightnessctl set 50% >/dev/null 2>&1 ;;
            3) brightnessctl set 25% >/dev/null 2>&1 ;;
            4) brightnessctl set 10% >/dev/null 2>&1 ;;
            5)
                NEW=$(ask_val "󰃠 Brightness" "Enter percentage (0-100)…")
                [[ "$NEW" =~ ^[0-9]+$ ]] && brightnessctl set "${NEW}%" >/dev/null 2>&1
                ;;
        esac
        ;;

    1)  # Output settings
        SUB=$(menu_idx "󰍹 ${FOCUSED_MON}" "Display options…" 3 \
            "$(ic '󰃟')SDR brightness$(dim "software brightness")" \
            "$(ic '󰹑')Resolution / refresh rate$(dim "switch monitor mode")" \
            "$(ic '󰌍')Back")
        case "$SUB" in
            0)
                S_IDX=$(menu_idx "󰃟 SDR (${FOCUSED_MON})" "Pick level…" 6 \
                    "$(ic '󰃠')1.5$(dim "extra bright")" \
                    "$(ic '󰃟')1.2$(dim "bright")" \
                    "$(ic '󰃟')1.0$(dim "normal")" \
                    "$(ic '󰃞')0.8$(dim "soft")" \
                    "$(ic '󰃞')0.6$(dim "dim")" \
                    "$(ic '󰏫')Custom…$(dim "e.g. 1.1")")
                case "$S_IDX" in
                    0) VAL="1.5" ;;
                    1) VAL="1.2" ;;
                    2) VAL="1.0" ;;
                    3) VAL="0.8" ;;
                    4) VAL="0.6" ;;
                    5) VAL=$(ask_val "󰃟 SDR" "e.g. 1.0") ;;
                    *) VAL="" ;;
                esac
                [[ "$VAL" =~ ^[0-9]+(\.[0-9]+)?$ ]] && hyprctl eval "hl.monitor({ output = '$FOCUSED_MON', sdrbrightness = $VAL })" >/dev/null 2>&1
                ;;
            1)
                MODES=$(hyprctl monitors 2>/dev/null | awk -v m="$FOCUSED_MON" '
                    $1 == "Monitor" { inb = ($2 == m) }
                    inb && /availableModes:/ { sub(/.*availableModes: /, ""); print; exit }')
                MODE_ARR=()
                MODE_LABELS=()
                for mo in $MODES; do
                    MODE_ARR+=("$mo")
                    MODE_LABELS+=("$(ic '󰹑')$(esc "$mo")")
                done
                if [[ ${#MODE_ARR[@]} -gt 0 ]]; then
                    M_IDX=$(menu_idx "󰹑 Mode (${FOCUSED_MON})" "Filter modes…" 8 "${MODE_LABELS[@]}")
                    if [[ -n "$M_IDX" ]]; then
                        PICK="${MODE_ARR[$M_IDX]}"
                        hyprctl eval "hl.monitor({ output = '$FOCUSED_MON', mode = '$PICK' })" >/dev/null 2>&1
                        notify "Display" "${FOCUSED_MON} → ${PICK}"
                    fi
                fi
                ;;
            2)
                exec "$0"
                ;;
        esac
        ;;

    2)  # Wi-Fi
        if ! command -v nmcli >/dev/null; then
            notify "nmcli missing" "sudo pacman -S networkmanager"
            exit 1
        fi
        if [[ -z "$WIFI_DEV" ]]; then
            notify "Wi-Fi" "No Wi-Fi adapter found"
            exit 1
        fi

        wifi_menu() {
            local rescan="${1:-no}"
            local radio
            radio=$(nmcli radio wifi 2>/dev/null || echo "enabled")
            local active_ssid
            active_ssid=$(nmcli -t -f ACTIVE,SSID device wifi list ifname "$WIFI_DEV" --rescan no 2>/dev/null | awk -F: '$1 == "yes" {sub(/^yes:/, ""); print; exit}')

            local saved_raw
            saved_raw=$(nmcli -t -f NAME,TYPE connection show 2>/dev/null | awk -F: '$2 == "802-11-wireless" {print $1}')

            local actions=() labels=() ssids=() secs=()

            if [[ "$radio" == "enabled" ]]; then
                if [[ -n "$active_ssid" ]]; then
                    actions+=("disconnect")
                    labels+=("<span color='#f38ba8'>󰤭</span>  Disconnect$(dim "$active_ssid")")
                fi
                while IFS=: read -r sig sec ssid; do
                    [[ -z "$ssid" || "$ssid" == "--" ]] && continue
                    local is_saved=0
                    grep -Fxq -- "$ssid" <<< "$saved_raw" && is_saved=1
                    local badge="${sig}%"
                    [[ -n "$sec" && "$sec" != "--" && "$is_saved" -eq 0 ]] && badge=" ${badge}"
                    [[ "$is_saved" -eq 1 && "$ssid" != "$active_ssid" ]] && badge="saved · ${badge}"

                    if [[ "$ssid" == "$active_ssid" ]]; then
                        labels+=("<span color='#a6e3a1'>●</span>  $(esc "$ssid")$(dim "connected · ${sig}%")")
                    else
                        labels+=("$(ic '󰤨')$(esc "$ssid")$(dim "$badge")")
                    fi
                    actions+=("connect:${#ssids[@]}")
                    ssids+=("$ssid")
                    secs+=("$sec")
                done < <(nmcli -t -f SIGNAL,SECURITY,SSID device wifi list ifname "$WIFI_DEV" --rescan "$rescan" 2>/dev/null | sort -t: -k1 -rn | awk -F: '!seen[$3]++')

                actions+=("rescan")
                labels+=("$(ic '󰑓')Rescan networks$(dim "refresh list")")
                actions+=("wifi_off")
                labels+=("<span color='#8c92b0'>󰤮</span>  Turn Wi-Fi off")
            else
                actions+=("wifi_on")
                labels+=("<span color='#a6e3a1'>󰤨</span>  Turn Wi-Fi on")
            fi

            local n_idx rc=0
            n_idx=$(printf '%s\n' "${labels[@]}" | rofi -dmenu -markup-rows -format i \
                -theme "$THEME" \
                -p "󰤨 Wi-Fi  (x/Del: forget)" \
                -kb-remove-char-forward "Control+d" \
                -kb-custom-1 "x,Delete" \
                -theme-str 'listview { lines: 9; }' \
                2>/dev/null) || rc=$?
            [[ -z "$n_idx" ]] && exit 0
            local act="${actions[$n_idx]}"

            if [[ "$rc" -eq 10 ]]; then
                if [[ "$act" == connect:* ]]; then
                    local i="${act#connect:}"
                    local ssid="${ssids[$i]}"
                    if grep -Fxq -- "$ssid" <<< "$saved_raw"; then
                        nmcli connection delete id "$ssid" >/dev/null 2>&1
                        notify "Wi-Fi" "Forgot $ssid"
                    else
                        notify "Wi-Fi" "$ssid is not a saved network"
                    fi
                    wifi_menu no
                fi
                exit 0
            fi

            case "$act" in
                disconnect)
                    nmcli device wifi disconnect "$WIFI_DEV" >/dev/null 2>&1
                    notify "Wi-Fi" "Disconnected from ${active_ssid}"
                    ;;
                rescan)
                    notify "Wi-Fi" "Scanning networks…"
                    wifi_menu yes
                    ;;
                wifi_off)
                    nmcli radio wifi off >/dev/null 2>&1
                    notify "Wi-Fi" "Turned off"
                    ;;
                wifi_on)
                    nmcli radio wifi on >/dev/null 2>&1
                    sleep 1
                    wifi_menu yes
                    ;;
                connect:*)
                    local i="${act#connect:}"
                    local ssid="${ssids[$i]}"
                    local sec="${secs[$i]}"
                    if [[ "$ssid" == "$active_ssid" ]]; then
                        nmcli device wifi disconnect "$WIFI_DEV" >/dev/null 2>&1
                        notify "Wi-Fi" "Disconnected from $ssid"
                        exit 0
                    fi
                    if grep -Fxq -- "$ssid" <<< "$saved_raw"; then
                        notify "Wi-Fi" "Connecting to ${ssid}…"
                        if nmcli connection up id "$ssid" >/dev/null 2>&1; then
                            notify "Wi-Fi" "Connected to $ssid"
                        else
                            notify "Wi-Fi" "Could not connect to $ssid"
                        fi
                    elif [[ -n "$sec" && "$sec" != "--" ]]; then
                        local pass
                        pass=$(rofi -dmenu -password -theme "$THEME" \
                            -p "󰤨 Password" \
                            -kb-row-down "Down" \
                            -kb-row-up "Up" \
                            -kb-accept-entry "Return,KP_Enter" \
                            -kb-cancel "Escape" \
                            -theme-str "inputbar { children: [ prompt, entry ]; } entry { placeholder: \"Password for $(esc "$ssid")…\"; } listview { lines: 0; }" \
                            2>/dev/null)
                        [[ -z "$pass" ]] && exit 0
                        notify "Wi-Fi" "Connecting to ${ssid}…"
                        if nmcli device wifi connect "$ssid" ifname "$WIFI_DEV" password "$pass" >/dev/null 2>&1; then
                            notify "Wi-Fi" "Connected to $ssid"
                        else
                            notify "Wi-Fi" "Wrong password or failed to connect"
                        fi
                    else
                        nmcli device wifi connect "$ssid" ifname "$WIFI_DEV" >/dev/null 2>&1 && notify "Wi-Fi" "Connected to $ssid"
                    fi
                    ;;
            esac
        }
        wifi_menu no
        ;;

    3)  # Bluetooth
        exec "$SCRIPT_DIR/bluetooth-menu.sh"
        ;;

    4)  # Power profile
        if ! command -v powerprofilesctl >/dev/null || ! powerprofilesctl list >/dev/null 2>&1; then
            CUR=$(cat /sys/class/power_supply/*/online 2>/dev/null | head -1)
            [[ "$CUR" == "1" ]] && notify "Power" "TLP is managing the profile (AC power)" || notify "Power" "TLP is managing the profile (Battery)"
            exit 0
        fi
        PP_IDX=$(menu_idx "󰓅 Power profile" "Current: ${PROF_HINT}" 3 \
            "$(ic '󰌪')Power saver$(dim "eco")" \
            "$(ic '󰗑')Balanced$(dim "normal")" \
            "$(ic '󰓅')Performance$(dim "max speed")")
        case "$PP_IDX" in
            0) powerprofilesctl set power-saver >/dev/null 2>&1 && notify "Power profile" "Power saver" ;;
            1) powerprofilesctl set balanced >/dev/null 2>&1 && notify "Power profile" "Balanced" ;;
            2) powerprofilesctl set performance >/dev/null 2>&1 && notify "Power profile" "Performance" ;;
        esac
        ;;

    5)  # Power menu (shutdown / reboot / suspend / lock)
        exec "$SCRIPT_DIR/power-actions.sh"
        ;;
esac

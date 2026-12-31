#!/usr/bin/env bash
#
# Bluetooth menu (Super+B and Hyper+P -> Bluetooth): clean rofi device menu.
#
set -uo pipefail

THEME="$HOME/.config/rofi/menu.rasi"

notify() { hyprctl notify 0 4000 "0xFFcba6f7" "${1:-Bluetooth}" "${2:-}" >/dev/null 2>&1 || true; }

esc() {
    local s="${1:-}"
    s="${s//&/&amp;}"
    s="${s//</&lt;}"
    s="${s//>/&gt;}"
    printf '%s' "$s"
}

dim() { printf "<span color='#8c92b0' size='9000'>  %s</span>" "$(esc "$1")"; }
ic()  { printf "<span color='%s'>%s</span>  " "$1" "$2"; }

if ! command -v bluetoothctl >/dev/null; then
    notify "bluetoothctl missing" "sudo pacman -S bluez"
    exit 1
fi

pick_menu() {
    local prompt="$1"; shift
    printf '%s\n' "$@" | rofi -dmenu -markup-rows -i -format i \
        -theme "$THEME" \
        -p "$prompt" \
        -kb-remove-char-forward "Control+d" \
        -kb-custom-1 "x,Delete" \
        -theme-str 'entry { placeholder: "Filter devices…"; } listview { lines: 9; }' \
        2>/dev/null
}

scan_devices() {
    declare -gA STATE NAME
    STATE=()
    NAME=()
    while read -r _ addr name; do
        [[ -z "$addr" ]] && continue
        STATE["$addr"]="connected"
        NAME["$addr"]="${name:-$addr}"
    done < <(timeout 1 bluetoothctl devices Connected 2>/dev/null)
    while read -r _ addr name; do
        [[ -z "$addr" || -n "${STATE[$addr]:-}" ]] && continue
        STATE["$addr"]="paired"
        NAME["$addr"]="${name:-$addr}"
    done < <(timeout 1 bluetoothctl devices Paired 2>/dev/null)
    while read -r _ addr name; do
        [[ -z "$addr" || -n "${STATE[$addr]:-}" ]] && continue
        STATE["$addr"]="known"
        NAME["$addr"]="${name:-$addr}"
    done < <(timeout 1 bluetoothctl devices 2>/dev/null)
}

run_menu() {
    PWR=$(timeout 1 bluetoothctl show 2>/dev/null | awk '/Powered:/ {print $2; exit}')
    if [[ -z "$PWR" ]]; then
        notify "Bluetooth" "bluetooth.service is not running (sudo systemctl restart bluetooth)"
        exit 1
    fi
    scan_devices

    local labels=() actions=()
    if [[ "$PWR" == "yes" ]]; then
        labels+=("$(ic '#a6e3a1' '󰂯')Bluetooth: On$(dim "turn off")")
        actions+=("toggle_off")
    else
        labels+=("$(ic '#8c92b0' '󰂲')Bluetooth: Off$(dim "turn on")")
        actions+=("toggle_on")
    fi

    # Connected devices first, then paired, then known
    for want in connected paired known; do
        for addr in "${!STATE[@]}"; do
            [[ "${STATE[$addr]}" != "$want" ]] && continue
            case "$want" in
                connected)
                    labels+=("$(ic '#a6e3a1' '●')$(esc "${NAME[$addr]}")$(dim "connected · disconnect")")
                    ;;
                paired)
                    labels+=("$(ic '#cba6f7' '○')$(esc "${NAME[$addr]}")$(dim "paired · connect")")
                    ;;
                *)
                    labels+=("$(ic '#8c92b0' '◌')$(esc "${NAME[$addr]}")$(dim "pair & connect")")
                    ;;
            esac
            actions+=("dev:$addr")
        done
    done

    labels+=("$(ic '#cba6f7' '󰑓')Scan for devices$(dim "10s scan")")
    actions+=("scan")

    local rc=0
    IDX=$(pick_menu "󰂯 Bluetooth  (x/Del: remove)" "${labels[@]}") || rc=$?
    [[ -z "$IDX" ]] && exit 0
    ACT="${actions[$IDX]}"

    if [[ "$rc" -eq 10 ]]; then
        if [[ "$ACT" == dev:* ]]; then
            ADDR="${ACT#dev:}"
            LABEL="${NAME[$ADDR]}"
            timeout 5 bluetoothctl remove "$ADDR" >/dev/null 2>&1
            notify "Bluetooth" "Removed $LABEL"
            run_menu
        fi
        exit 0
    fi

    case "$ACT" in
        toggle_off)
            bluetoothctl power off >/dev/null 2>&1
            notify "Bluetooth" "Turned off"
            ;;
        toggle_on)
            bluetoothctl power on >/dev/null 2>&1
            notify "Bluetooth" "Turned on"
            ;;
        scan)
            notify "Bluetooth" "Scanning for 10 seconds…"
            bluetoothctl --timeout 10 scan on >/dev/null 2>&1
            run_menu
            ;;
        dev:*)
            ADDR="${ACT#dev:}"
            LABEL="${NAME[$ADDR]}"
            case "${STATE[$ADDR]}" in
                connected)
                    timeout 10 bluetoothctl disconnect "$ADDR" >/dev/null 2>&1
                    notify "Bluetooth" "Disconnected $LABEL"
                    ;;
                paired)
                    timeout 15 bluetoothctl connect "$ADDR" >/dev/null 2>&1
                    if timeout 5 bluetoothctl info "$ADDR" 2>/dev/null | grep -q "Connected: yes"; then
                        notify "Bluetooth" "Connected $LABEL"
                    else
                        notify "Bluetooth" "Could not connect $LABEL"
                    fi
                    ;;
                *)
                    # Register a transient NoInputNoOutput agent so earbuds/headphones
                    # don't fail with org.bluez.Error.AuthenticationRejected
                    {
                        echo "power on"
                        echo "pairable on"
                        echo "agent NoInputNoOutput"
                        echo "default-agent"
                        sleep 1
                        echo "pair $ADDR"
                        sleep 8
                        echo "trust $ADDR"
                        sleep 1
                        echo "connect $ADDR"
                        sleep 5
                        echo "quit"
                    } | timeout 25 bluetoothctl >/dev/null 2>&1
                    INFO=$(timeout 5 bluetoothctl info "$ADDR" 2>/dev/null || true)
                    if grep -q "Connected: yes" <<< "$INFO"; then
                        notify "Bluetooth" "Paired & connected $LABEL"
                    elif grep -q "Paired: yes" <<< "$INFO"; then
                        notify "Bluetooth" "Paired $LABEL (not connected)"
                    else
                        notify "Bluetooth" "Failed to pair $LABEL (put in pairing mode?)"
                    fi
                    ;;
            esac
            ;;
    esac
}

run_menu

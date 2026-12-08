#!/usr/bin/env bash
#
# Bluetooth menu: pick a device to connect to or disconnect.
#
#   bluetooth-menu.sh
#
# Shows the adapter state, every known device (connected ones first) and can
# scan for new ones.  Built with wofi, like the other menus.
#
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
THEME="$SCRIPT_DIR/wofi-theme.css"

notify() { hyprctl notify 0 4000 "0xFFFFFFFF" "${1:-bluetooth}" "${2:-}" >/dev/null 2>&1 || true; }

if ! command -v bluetoothctl >/dev/null; then
    notify "bluetoothctl missing" "sudo pacman -S bluez"
    exit 1
fi

menu() {
    local title="$1" prompt="$2"; shift 2
    local lines=()
    for e in "$@"; do lines+=("$e"); done
    printf '%s\n' "${lines[@]}" | wofi --dmenu --normal-window --insensitive \
        --style="$THEME" --prompt="$prompt" --title="$title" --lines 12 \
        --width 480 --location center --cache-file /dev/null 2>/dev/null
}

# --- adapter ---------------------------------------------------------------
PWR=$(bluetoothctl show 2>/dev/null | grep -m1 "Powered:" | awk '{print $2}')
if [[ "$PWR" == "yes" ]]; then
    ADAPTER_LINE="Adapter: on"
    ADAPTER_DESC="Enter to turn the radio off"
else
    ADAPTER_LINE="Adapter: off"
    ADAPTER_DESC="Enter to turn the radio on"
fi

# --- devices ---------------------------------------------------------------
declare -A STATE NAME
while read -r _ addr name; do
    [[ -z "$addr" ]] && continue
    STATE["$addr"]="connected"
    NAME["$addr"]="${name:-$addr}"
done < <(bluetoothctl devices Connected 2>/dev/null)

while read -r _ addr name; do
    [[ -z "$addr" ]] && continue
    [[ -n "${STATE[$addr]:-}" ]] && continue
    STATE["$addr"]="paired"
    NAME["$addr"]="${name:-$addr}"
done < <(bluetoothctl devices Paired 2>/dev/null)

# devices that are known but not paired show up too - they can be paired
while read -r _ addr name; do
    [[ -z "$addr" ]] && continue
    [[ -n "${STATE[$addr]:-}" ]] && continue
    STATE["$addr"]="known"
    NAME["$addr"]="${name:-$addr}"
done < <(bluetoothctl devices 2>/dev/null)

build_items() {
    local -n arr=$1
    arr=("$ADAPTER_LINE"$'\t'"$ADAPTER_DESC" "──────" "")
    local addr
    for addr in "${!STATE[@]}"; do
        case "${STATE[$addr]}" in
            connected) arr+=("● ${NAME[$addr]}"$'\t'"connected - Enter to disconnect") ;;
            paired)    arr+=("○ ${NAME[$addr]}"$'\t'"paired - Enter to connect") ;;
            *)         arr+=("○ ${NAME[$addr]}"$'\t'"not paired - Enter to pair and connect") ;;
        esac
    done
    arr+=("──────" "" "Scan for devices"$'\t'"Enter to scan for new devices")
}

ITEMS=()
build_items ITEMS
CHOICE=$(menu "Bluetooth" "Type to filter, Enter to select" "${ITEMS[@]}")

[[ -z "$CHOICE" ]] && exit 0
# wofi returns the full line including the tab-separated description
CHOICE="${CHOICE%%$'\t'*}"

if [[ "$CHOICE" == "$ADAPTER_LINE" ]]; then
    if [[ "$PWR" == "yes" ]]; then
        bluetoothctl power off >/dev/null 2>&1
        notify "bluetooth" "turned off"
    else
        bluetoothctl power on >/dev/null 2>&1
        notify "bluetooth" "turned on"
    fi
    exit 0
fi

if [[ "$CHOICE" == "Scan for devices" ]]; then
    notify "bluetooth" "scanning for 10 seconds..."
    bluetoothctl --timeout 10 scan on >/dev/null 2>&1
    # rebuild the list with everything that was found
    while read -r _ addr name; do
        [[ -z "$addr" ]] && continue
        [[ -n "${STATE[$addr]:-}" ]] && continue
        STATE["$addr"]="known"
        NAME["$addr"]="${name:-$addr}"
    done < <(bluetoothctl devices 2>/dev/null)
    ITEMS=()
    build_items ITEMS
    CHOICE=$(menu "Bluetooth" "Type to filter, Enter to select" "${ITEMS[@]}")
    [[ -z "$CHOICE" ]] && exit 0
    CHOICE="${CHOICE%%$'\t'*}"
fi

# --- act on the chosen device ----------------------------------------------
LABEL="${CHOICE#● }"
LABEL="${LABEL#○ }"
ADDR=""
for addr in "${!STATE[@]}"; do
    if [[ "${NAME[$addr]}" == "$LABEL" ]]; then
        ADDR="$addr"
        break
    fi
done

[[ -z "$ADDR" ]] && exit 0

case "${STATE[$ADDR]}" in
    connected)
        timeout 10 bluetoothctl disconnect "$ADDR" >/dev/null 2>&1
        notify "bluetooth" "disconnected $LABEL"
        ;;
    paired)
        timeout 15 bluetoothctl connect "$ADDR" >/dev/null 2>&1
        if timeout 5 bluetoothctl info "$ADDR" 2>/dev/null | grep -q "Connected: yes"; then
            notify "bluetooth" "connected $LABEL"
        else
            notify "bluetooth" "could not connect $LABEL"
        fi
        ;;
    *)
        timeout 20 bluetoothctl pair "$ADDR" >/dev/null 2>&1
        timeout 15 bluetoothctl trust "$ADDR" >/dev/null 2>&1
        timeout 15 bluetoothctl connect "$ADDR" >/dev/null 2>&1
        notify "bluetooth" "paired and connected $LABEL"
        ;;
esac

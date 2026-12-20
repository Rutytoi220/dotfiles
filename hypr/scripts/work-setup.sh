#!/usr/bin/env bash
#
# Meta+W: Fast 3-monitor (or 2-monitor) work layout launcher.
# Matches monitors by connector name so swapping HDMI-A-1 won't break it.
#
#   3 monitors (HDMI-A-1 + DP-1 + eDP-1):
#     - eDP-1    : sw-tui (left), discordo (right-top), stoat-tui (right-bottom)
#     - HDMI-A-1 : qutebrowser (full)
#     - DP-1     : qutebrowser (left), agy ChienGPT (right-top), ChienGPT shell (right-bottom)
#
#   2 monitors (DP-1 + eDP-1, no HDMI-A-1):
#     - DP-1     : qutebrowser (left), agy ChienGPT (right-top), ChienGPT shell (right-bottom)
#
set -uo pipefail

notify() {
    hyprctl notify 0 3000 "0xFFcba6f7" "${1:-Workspace}" "${2:-}" >/dev/null 2>&1 || true
}

focus_mon_ws() {
    local mon="$1" ws="$2"
    hyprctl dispatch "hl.dsp.focus({ monitor = '$mon' })" >/dev/null 2>&1
    hyprctl dispatch "hl.dsp.focus({ workspace = $ws })" >/dev/null 2>&1
}

get_mon_ws() {
    hyprctl -j monitors 2>/dev/null | jq -r --arg m "$1" '.[] | select(.name == $m) | .activeWorkspace.id // empty'
}

has_class_on_ws() {
    local cls="$1" ws="$2"
    hyprctl -j clients 2>/dev/null | jq -e --arg c "$cls" --argjson w "$ws" \
        'any(.[]; .workspace.id == $w and (.class == $c or .initialClass == $c))' >/dev/null 2>&1
}

count_qb_on_ws() {
    local ws="$1"
    hyprctl -j clients 2>/dev/null | jq --argjson w "$ws" \
        '[.[] | select(.workspace.id == $w and ((.class + .initialClass) | ascii_downcase | contains("qutebrowser")))] | length'
}

wait_for_class_on_ws() {
    local cls="$1" ws="$2" max_tries="${3:-25}" i=0
    while (( i < max_tries )); do
        has_class_on_ws "$cls" "$ws" && return 0
        sleep 0.08
        ((i++))
    done
    return 1
}

wait_for_qb_count() {
    local ws="$1" want="$2" max_tries="${3:-35}" i=0
    while (( i < max_tries )); do
        local cur
        cur=$(count_qb_on_ws "$ws")
        [[ "${cur:-0}" -ge "$want" ]] && return 0
        sleep 0.08
        ((i++))
    done
    return 1
}

WS_HDMI=$(get_mon_ws "HDMI-A-1")
WS_DP=$(get_mon_ws "DP-1")
WS_EDP=$(get_mon_ws "eDP-1")

if [[ -z "$WS_DP" || -z "$WS_EDP" ]]; then
    notify "Work Setup" "Needs at least DP-1 and eDP-1 connected"
    exit 1
fi

SHARED_CFG="$HOME/.config/qutebrowser/config.py"
SHARED_QM="$HOME/.config/qutebrowser/quickmarks"
SHARED_GM="$HOME/.config/qutebrowser/greasemonkey"
CHIEN_DIR="$HOME/Documents/ChienGPT"
QB_BASE="$HOME/.local/share/qutebrowser-work"
[[ -f "$HOME/.config/shell/local.env" ]] && source "$HOME/.config/shell/local.env"
SWINGMUSIC_URL="${SWINGMUSIC_URL:-https://music.example.invalid/}"

mkdir -p "$QB_BASE/config" "$QB_BASE/data/sessions" "$QB_BASE/cache"
ln -sfn "$SHARED_QM" "$QB_BASE/config/quickmarks"
ln -sfn "$SHARED_GM" "$QB_BASE/data/greasemonkey"

qb_is_running() {
    pgrep -f "qutebrowser.*qutebrowser-work" >/dev/null 2>&1
}

find_class_addr_on_ws() {
    local cls="$1" ws="$2"
    hyprctl -j clients 2>/dev/null | jq -r --arg c "$cls" --argjson w "$ws" \
        'first(.[] | select(.workspace.id == $w and (.class == $c or .initialClass == $c)) | .address) // empty'
}

all_class_addrs() {
    local cls="$1"
    hyprctl -j clients 2>/dev/null | jq -r --arg c "$cls" \
        '.[] | select(.class == $c or .initialClass == $c) | .address'
}

launch_term_on_mon() {
    local mon="$1" ws="$2" cls="$3"; shift 3
    if has_class_on_ws "$cls" "$ws"; then
        return 0
    fi
    local before_addrs
    before_addrs=$(all_class_addrs "$cls")
    focus_mon_ws "$mon" "$ws"
    setsid -f kitty --class "$cls" "$@" >/dev/null 2>&1
    # Wait for the NEW window address to appear (never touch windows on other workspaces)
    local i=0 new_addr=""
    while (( i < 30 )); do
        while IFS= read -r a; do
            [[ -z "$a" ]] && continue
            if ! grep -Fxq -- "$a" <<< "$before_addrs"; then
                new_addr="$a"
                break
            fi
        done < <(all_class_addrs "$cls")
        if [[ -n "$new_addr" ]]; then
            local cur_ws
            cur_ws=$(hyprctl -j clients 2>/dev/null | jq -r --arg a "$new_addr" 'first(.[] | select(.address == $a) | .workspace.id) // empty')
            if [[ "$cur_ws" != "$ws" ]]; then
                hyprctl dispatch "hl.dsp.focus({ window = 'address:$new_addr' })" >/dev/null 2>&1
                hyprctl dispatch "hl.dsp.window.move({ workspace = $ws })" >/dev/null 2>&1
            fi
            return 0
        fi
        sleep 0.08
        ((i++))
    done
}

launch_qb_on_mon() {
    local mon="$1" ws="$2" mode="$3"; shift 3
    local before
    before=$(count_qb_on_ws "$ws")
    [[ "${before:-0}" -ge 1 ]] && return 0

    focus_mon_ws "$mon" "$ws"
    if ! qb_is_running; then
        if [[ -f "$QB_BASE/data/sessions/_autosave.yml" && "$mode" == "restore" ]]; then
            setsid -f "$HOME/.local/bin/qutebrowser-default" >/dev/null 2>&1
        else
            setsid -f "$HOME/.local/bin/qutebrowser-default" "$@" >/dev/null 2>&1
        fi
    else
        local cmds=(":open -w $1")
        shift
        for u in "$@"; do
            cmds+=(":open -t $u")
        done
        "$HOME/.local/bin/qutebrowser-default" "${cmds[@]}" >/dev/null 2>&1
    fi
    wait_for_qb_count "$ws" $((before + 1)) 35
}

setup_dp_layout() {
    local ws="$1"
    if [[ -f "$QB_BASE/data/sessions/_autosave.yml" ]] && ! qb_is_running; then
        launch_qb_on_mon "DP-1" "$ws" "restore"
    else
        launch_qb_on_mon "DP-1" "$ws" "seed" \
            "https://www.youtube.com/" \
            "$SWINGMUSIC_URL" \
            "https://chatgpt.com/" \
            "https://gemini.google.com/"
    fi
    launch_term_on_mon "DP-1" "$ws" "ws-chien-agy" --directory "$CHIEN_DIR" \
        -e bash -lc 'agy --conversation=ada1bae1-66b2-4be1-87fe-97c7115d2b91; exec bash'
    local agy_addr
    agy_addr=$(find_class_addr_on_ws "ws-chien-agy" "$ws")
    [[ -n "$agy_addr" ]] && hyprctl dispatch "hl.dsp.focus({ window = 'address:$agy_addr' })" >/dev/null 2>&1
    launch_term_on_mon "DP-1" "$ws" "ws-chien-sh" --directory "$CHIEN_DIR"
}

if [[ -n "$WS_HDMI" ]]; then
    # 1. Focus eDP-1: sw-tui (left), discordo (right-top), stoat-tui (right-bottom)
    launch_term_on_mon "eDP-1" "$WS_EDP" "ws-sw-tui" -e sw-tui
    launch_term_on_mon "eDP-1" "$WS_EDP" "ws-discordo" -e discordo
    dc_addr=$(find_class_addr_on_ws "ws-discordo" "$WS_EDP")
    [[ -n "$dc_addr" ]] && hyprctl dispatch "hl.dsp.focus({ window = 'address:$dc_addr' })" >/dev/null 2>&1
    launch_term_on_mon "eDP-1" "$WS_EDP" "ws-stoat-tui" -e stoat-tui

    # 2. Focus HDMI-A-1: qutebrowser (full)
    if [[ -f "$QB_BASE/data/sessions/_autosave.yml" ]]; then
        launch_qb_on_mon "HDMI-A-1" "$WS_HDMI" "restore"
    else
        launch_qb_on_mon "HDMI-A-1" "$WS_HDMI" "seed" \
            "https://gemini.google.com/" \
            "https://chatgpt.com/" \
            "$SWINGMUSIC_URL" \
            "https://monkeytype.com/" \
            "https://github.com/"
    fi

    # 3. Focus DP-1: qutebrowser (left), agy (right-top), ChienGPT shell (right-bottom)
    setup_dp_layout "$WS_DP"

    focus_mon_ws "HDMI-A-1" "$WS_HDMI"
    notify "Work Setup" "Done (HDMI-A-1: $WS_HDMI · DP-1: $WS_DP · eDP-1: $WS_EDP)"
else
    # 2-monitor mode (eDP-1 + DP-1 only)
    setup_dp_layout "$WS_DP"
    focus_mon_ws "DP-1" "$WS_DP"
    notify "Work Setup" "Done (DP-1: $WS_DP)"
fi

#!/usr/bin/env bash
#
# Scroll the focused window while Hyper+HJKL is held.
#
#   scroll-dir.sh start h|j|k|l   (on key press)
#   scroll-dir.sh stop            (on key release)
#
# Hyprland's bind repeat cannot be used here: every pointer-axis event clears
# the active keybind repeat list (KeybindManager::onAxisEvent), and the scroll
# itself is an axis event, so a "binde" stops repeating after the first tick.
# The repeat loop therefore lives in this script and runs until the release
# bind calls "stop".
#
set -uo pipefail

DIR="${HYPR_SCROLL_DIR:-$HOME/.cache/hypr-scroll}"
SCROLL="${HYPR_SCROLL_BIN:-$HOME/.local/bin/hypr-scroll}"
STEPS=3
INTERVAL=0.05      # ~20 scroll steps per second
MAX_SECS=6         # safety net, in case the release bind is missed

usage() {
    echo "usage: $0 start h|j|k|l | stop" >&2
}

stop_loop() {
    rm -f "$DIR/token"
    if [[ -f "$DIR/loop.pid" ]]; then
        local pid
        pid=$(cat "$DIR/loop.pid" 2>/dev/null || true)
        # only kill it if it really is one of our loops (the pid could have
        # been reused if a previous stop raced with a start)
        if [[ -n "$pid" ]] && grep -qa "scroll-dir.sh" "/proc/$pid/cmdline" 2>/dev/null; then
            kill "$pid" 2>/dev/null || true
        fi
        rm -f "$DIR/loop.pid"
    fi
}

restore_pointer() {
    if [[ -f "$DIR/origin" ]]; then
        local ox oy addr
        read -r ox oy addr < "$DIR/origin" || true
        if [[ -n "${ox:-}" && -n "${oy:-}" ]]; then
            hyprctl eval "
                hl.config({ input = { follow_mouse = 0 } })
                hl.dispatch(hl.dsp.cursor.move({ x = $ox, y = $oy }))
                if '${addr:-}' ~= '' then
                    hl.dispatch(hl.dsp.focus({ window = 'address:${addr:-}' }))
                end
                hl.timer(function() hl.config({ input = { follow_mouse = 1 } }) end, { timeout = 80, type = 'oneshot' })
            " >/dev/null 2>&1 || true
        fi
        rm -f "$DIR/origin"
    fi
}

start() {
    local d="${1:-}"
    case "$d" in
        h|l|k|j) ;;
        *) usage; exit 1 ;;
    esac

    local t0
    t0=$(date +%s%N)
    mkdir -p "$DIR"

    # Starting a different direction replaces the running loop.
    stop_loop

    # A leftover origin means a previous burst died without a release.
    restore_pointer

    # Warp the pointer onto the focused window once, and remember where it
    # was so it can be put back when the key is released.
    local ax ay aw ah addr
    read -r ax ay aw ah addr < <(hyprctl -j activewindow 2>/dev/null | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
    x, y = d.get("at", [0, 0])
    w, h = d.get("size", [1, 1])
    print(x, y, w, h, d.get("address", ""))
except Exception:
    print(0, 0, 1, 1, "")
')
    local cx=$(( ax + aw / 2 ))
    local cy=$(( ay + ah / 2 ))
    echo "$(hyprctl cursorpos 2>/dev/null | tr ',' ' ') ${addr:-}" > "$DIR/origin" || true
    hyprctl dispatch "hl.dsp.cursor.move({ x = $cx, y = $cy })" >/dev/null 2>&1 || true

    local dx=0 dy=0
    case "$d" in
        h) dx=$((-STEPS)) ;;
        l) dx=$((STEPS)) ;;
        k) dy=$((-STEPS)) ;;
        j) dy=$((STEPS)) ;;
    esac

    # If the key was released while this start was still running, don't
    # leave a loop behind.
    if [[ -f "$DIR/stopmark" ]] && (( $(cat "$DIR/stopmark" 2>/dev/null || echo 0) > t0 )); then
        restore_pointer
        exit 0
    fi

    local token="$$-$(date +%s%N)"
    printf '%s\n' "$token" > "$DIR/token"

    (
        local end=$(( SECONDS + MAX_SECS ))
        while [[ "$(cat "$DIR/token" 2>/dev/null)" == "$token" ]] && (( SECONDS < end )); do
            "$SCROLL" "$dx" "$dy" >/dev/null 2>&1 || true
            sleep "$INTERVAL"
        done
    ) &
    echo $! > "$DIR/loop.pid"
}

stop() {
    mkdir -p "$DIR"
    stop_loop
    restore_pointer
    date +%s%N > "$DIR/stopmark"
}

case "${1:-}" in
    start) start "${2:-}" ;;
    stop) stop ;;
    h|j|k|l) start "$1" ;;   # compatibility with the old per-tick invocation
    *) usage; exit 1 ;;
esac

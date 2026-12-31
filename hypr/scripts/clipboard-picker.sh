#!/usr/bin/env bash
#
# SUPER+V: show the clipboard history in a floating kitty window (fzf list +
# live preview of the highlighted clip), put the selected entry back on the
# clipboard, restore focus to the window that was active before the picker,
# and paste it there.
#
set -uo pipefail

CLIPHIST="$HOME/.local/bin/cliphist"
TUI="$HOME/.config/hypr/scripts/clipboard-picker-tui.sh"

# Remember which window should receive the paste (the picker takes focus).
read -r FOCUS_CLASS FOCUS_PID FOCUS_ADDR < <(hyprctl -j activewindow 2>/dev/null | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
    print(d.get("class", ""), d.get("pid", 0), d.get("address", ""))
except Exception:
    print("", 0, "")
')

if [[ ! -x "$CLIPHIST" ]]; then
    notify-send -a "Clipboard" "cliphist is not installed" 2>/dev/null || true
    exit 1
fi

LIST=$("$CLIPHIST" list 2>/dev/null)
if [[ -z "$LIST" ]]; then
    notify-send -a "Clipboard" "Clipboard history is empty" 2>/dev/null || \
        hyprctl notify 1 3000 0 "Clipboard history is empty" >/dev/null 2>&1
    exit 0
fi

result=$(mktemp)
done_file=$(mktemp)
rm -f "$result" "$done_file"

# Floating picker window (window rule "cliphist-picker" in hyprland.lua).
kitty --class cliphist-picker --title "Clipboard history" \
    -o background_opacity=0.95 \
    -o background='#1e1e2e' \
    -o foreground='#cdd6f4' \
    -e "$TUI" "$result" "$done_file" >/dev/null 2>&1 &
kitty_pid=$!

# Wait for the picker to close (the TUI touches $done_file on exit).
waited=0
while [[ ! -e "$done_file" ]]; do
    sleep 0.1
    waited=$((waited + 1))
    if ((waited > 3600)); then           # 6 min hard stop
        break
    fi
    if ! kill -0 "$kitty_pid" 2>/dev/null && [[ ! -e "$done_file" ]]; then
        sleep 0.2                       # give the TUI a moment to finish
        break
    fi
done

id=""
[[ -s "$result" ]] && id=$(<"$result")
rm -f "$result" "$done_file"

# Esc / no selection / picker failure: change nothing.
[[ -n "$id" ]] || exit 0
[[ "$id" =~ ^[0-9]+$ ]] || exit 1

tmp=$(mktemp)
if ! "$CLIPHIST" decode "$id" >"$tmp" 2>/dev/null; then
    rm -f "$tmp"
    exit 1
fi

# Advertise the real MIME type for images so apps do not receive a PNG as text.
mime=$(file -b --mime-type "$tmp" 2>/dev/null)
if [[ "$mime" == image/* ]]; then
    if ! wl-copy --type "$mime" <"$tmp"; then
        rm -f "$tmp"
        exit 1
    fi
else
    if ! wl-copy <"$tmp"; then
        rm -f "$tmp"
        exit 1
    fi
fi
rm -f "$tmp"

# Let the picker window finish closing, then return to the original window.
sleep 0.15
[[ -n "$FOCUS_ADDR" ]] && hyprctl dispatch "hl.dsp.focus({ window = 'address:$FOCUS_ADDR' })" >/dev/null 2>&1
sleep 0.15

if [[ "$FOCUS_CLASS" == "kitty" ]]; then
    SOCK="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/kitty-$FOCUS_PID"
    if [[ -S "$SOCK" ]] && timeout 5 kitty @ --to "unix:$SOCK" action paste_from_clipboard >/dev/null 2>&1; then
        exit 0
    fi

    # kitty's own paste shortcut, if its remote-control socket is unavailable
    if [[ -n "$FOCUS_ADDR" ]] && hyprctl dispatch "hl.dsp.send_shortcut({ mods = 'CTRL SHIFT', key = 'V', window = 'address:$FOCUS_ADDR' })" 2>/dev/null | grep -q '^ok$'; then
        exit 0
    fi

    sleep 0.25
    "$HOME/.local/bin/hypr-paste" --combo ctrl+shift+v
    exit 0
fi

# Everything else: ctrl+v with an explicit Ctrl mask, so a Super that is
# still held does not turn it into Ctrl+Super+V.
if [[ -n "$FOCUS_ADDR" ]] && hyprctl dispatch "hl.dsp.send_shortcut({ mods = 'CTRL', key = 'V', window = 'address:$FOCUS_ADDR' })" 2>/dev/null | grep -q '^ok$'; then
    exit 0
fi

sleep 0.25
"$HOME/.local/bin/hypr-paste" --combo ctrl+v

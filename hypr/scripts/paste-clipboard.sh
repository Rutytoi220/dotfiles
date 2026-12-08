#!/usr/bin/env bash
#
# Paste the clipboard into the focused window (SUPER+V).
#
# kitty can paste from the Wayland clipboard itself, so when the focused
# window belongs to kitty its remote control socket is used.  kitty creates
# the socket at $XDG_RUNTIME_DIR/kitty-<pid> (or at the fixed listen_on path),
# and the pid is the one Hyprland reports for the window.
#
# For everything else send ctrl+v through the virtual keyboard (hypr-paste).
#
set -uo pipefail

PASTE="$HOME/.local/bin/hypr-paste"

# --- which window has the focus? --------------------------------------------
read -r FOCUS_CLASS FOCUS_PID FOCUS_ADDR < <(hyprctl -j activewindow 2>/dev/null | python3 -c '
import json,sys
try:
    d = json.load(sys.stdin)
    print(d.get("class", ""), d.get("pid", 0), d.get("address", ""))
except Exception:
    print("", 0, "")
')

# --- kitty: it can paste on its own -----------------------------------------
if [[ "$FOCUS_CLASS" == "kitty" ]]; then
    RUNTIME="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    sockets=()

    # The focused window's own kitty instance is the correct target.  Do not
    # trust KITTY_LISTEN_ON first: a Hyprland exec inherits the environment,
    # but the focused window can belong to a different kitty instance.
    sockets+=("$RUNTIME/kitty-$FOCUS_PID")
    if [[ -n "${KITTY_LISTEN_ON:-}" ]]; then
        sockets+=("${KITTY_LISTEN_ON#unix:}")
    fi
    sockets+=("$RUNTIME/kitty")

    for sock in "${sockets[@]}"; do
        [[ -S "$sock" ]] || continue
        if timeout 5 kitty @ --to "unix:$sock" action paste_from_clipboard >/dev/null 2>&1; then
            exit 0
        fi
    done

    # No usable remote control socket.  Sending ctrl+v to a terminal would
    # just insert a literal ^V, so don't fall through to that.
    hyprctl notify 0 3000 "0xFFFFFFFF" "paste: kitty remote control unavailable" >/dev/null 2>&1
    exit 1
fi

# --- everything else: send ctrl+v through the compositor ---------------------
# The bind fires while Super is still held, so a normal virtual-keyboard
# ctrl+v would reach the app as Ctrl+Super+V and do nothing.  sendshortcut
# sends the key with an explicit Ctrl modifier mask, which replaces the
# held Super for the app.
if [[ -n "$FOCUS_ADDR" ]] && hyprctl dispatch "hl.dsp.send_shortcut({ mods = 'CTRL', key = 'V', window = 'address:$FOCUS_ADDR' })" 2>/dev/null | grep -q '^ok$'; then
    exit 0
fi

# Fallback for compositors without sendshortcut: wait for the Super key to be
# released, then send ctrl+v through the virtual keyboard.
sleep 0.25
if [[ -x "$PASTE" ]]; then
    "$PASTE" && exit 0
fi

hyprctl notify 0 3000 "0xFFFFFFFF" "paste: no clipboard backend available" >/dev/null 2>&1
exit 1

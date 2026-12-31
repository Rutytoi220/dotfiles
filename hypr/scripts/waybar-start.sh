#!/usr/bin/env bash
# Ensure only one instance of Waybar runs via systemd user service
if command -v systemctl >/dev/null 2>&1; then
    # Kill any unmanaged orphan waybar processes outside systemd
    for pid in $(pgrep -x waybar 2>/dev/null); do
        if ! systemctl --user status waybar.service 2>/dev/null | grep -q "Main PID: $pid"; then
            kill -9 "$pid" 2>/dev/null || true
        fi
    done
    exec systemctl --user restart waybar.service
else
    pkill -x waybar 2>/dev/null || true
    exec waybar -c "$HOME/.config/waybar/config.jsonc" -s "$HOME/.config/waybar/style.css"
fi

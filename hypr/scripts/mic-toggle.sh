#!/usr/bin/env bash
set -euo pipefail

wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle

# Signal Waybar to refresh custom/mic instantly
pkill -RTMIN+8 waybar 2>/dev/null || true

# Inspect status and send instant Hyprland visual feedback
if wpctl get-volume @DEFAULT_AUDIO_SOURCE@ | grep -Fq "[MUTED]"; then
    hyprctl notify 0 1500 "0xFFE06C75" "Mic: MUTED" >/dev/null 2>&1 || true
else
    hyprctl notify 1 1500 "0xFF98C379" "Mic: LIVE" >/dev/null 2>&1 || true
fi

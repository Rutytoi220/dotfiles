#!/usr/bin/env bash
set -uo pipefail

MUTED=false
if wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null | grep -Fq '[MUTED]'; then
    MUTED=true
elif pactl get-source-mute @DEFAULT_SOURCE@ 2>/dev/null | grep -Fq 'yes'; then
    MUTED=true
fi

MIC_LIVE=$(printf '%b' '\uf130')
MIC_MUTE=$(printf '%b' '\U000f036c')

if [ "$MUTED" = true ]; then
    printf '{"text": "%s", "tooltip": "Microphone: MUTED (Click or Right Shift to unmute)", "class": "muted"}\n' "$MIC_MUTE"
else
    VOL=$(pactl get-source-volume @DEFAULT_SOURCE@ 2>/dev/null | grep -oE '[0-9]+%' | head -1 || echo "100%")
    printf '{"text": "%s", "tooltip": "Microphone: LIVE (%s)", "class": "live"}\n' "$MIC_LIVE" "$VOL"
fi

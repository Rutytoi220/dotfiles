#!/usr/bin/env bash
# Volume icon + level for the waybar.
#
# The icons come from the Nerd Font (installed in ~/.local/share/fonts).
# They are rendered in the *proportional* variant of that font: the monospaced
# variant squeezes every icon into a narrow cell, which makes them look
# squashed and sit at different heights.
#
#   U+F027  speaker with one sound wave
#   U+F028  speaker with three sound waves
#   U+F026  speaker without a wave (muted)
set -uo pipefail

SPK_LOW=$(printf '%b' '\uf027')
SPK_HIGH=$(printf '%b' '\uf028')
SPK_MUTE=$(printf '%b' '\uf026')   # speaker without any wave = muted

# the icons live in a span with their own font, the text stays in the
# monospaced font of the stylesheet
ICON_FONT='JetBrainsMono Nerd Font 16'

VOL=$(pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null | grep -oE '[0-9]+%' | head -1 | tr -d '%')
MUTED=$(pactl get-sink-mute @DEFAULT_SINK@ 2>/dev/null | grep -oE '\b(yes|no)\b' | head -1)
SINK=$(pactl get-default-sink 2>/dev/null)

# waybar shows stderr as the tooltip
echo "$SINK" >&2

if [[ "${MUTED:-no}" == "yes" ]]; then
    printf '<span font="%s">%s</span>' "$ICON_FONT" "$SPK_MUTE"
elif [[ -n "${VOL:-}" && "$VOL" -lt 50 ]]; then
    printf '<span font="%s">%s</span> %s%%' "$ICON_FONT" "$SPK_LOW" "$VOL"
else
    printf '<span font="%s">%s</span> %s%%' "$ICON_FONT" "$SPK_HIGH" "${VOL:-0}"
fi

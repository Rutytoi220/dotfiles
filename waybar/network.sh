#!/usr/bin/env bash
# One monochrome icon per connected network type - both if both are up.
#   U+F0E8  sitemap - three networked computers (ethernet)
#   U+F1EB  wifi
#
# The two icons are printed as two separate spans with a space between them:
# without the separator they sit flush against each other and read as a single
# glyph.
#
# The icons are rendered in the proportional variant of the Nerd Font - the
# monospaced one squashes them into narrow cells.
set -uo pipefail

WIFI=$(nmcli -t -f DEVICE,TYPE,STATE device 2>/dev/null | awk -F: '$2=="wifi" && $3=="connected"{print $1; exit}')
ETH=$(nmcli -t -f DEVICE,TYPE,STATE device 2>/dev/null | awk -F: '$2=="ethernet" && $3=="connected"{print $1; exit}')

ETH_ICON=$(printf '%b' '\U000f0200')    # ethernet plug / jack
WIFI_ICON=$(printf '%b' '\uf1eb')    # wifi

ICON_FONT='JetBrainsMono Nerd Font 16'

OUT=""
if [ -n "$ETH" ]; then
    OUT="<span font=\"$ICON_FONT\">$ETH_ICON</span>"
fi
if [ -n "$WIFI" ]; then
    # the space is the point: kept apart, never merged into one glyph
    [ -n "$OUT" ] && OUT="$OUT "
    OUT="${OUT}<span font=\"$ICON_FONT\">$WIFI_ICON</span>"
fi

[ -z "$OUT" ] && exit 0
echo "$OUT"

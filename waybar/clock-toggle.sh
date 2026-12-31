#!/usr/bin/env bash
# Flip the system clock between 12h and 24h.
#
# This exists because "gsettings toggle" is not a gsettings command (the
# valid verbs are get/set/reset/range/describe/list-schemas/list-keys/
# writable), so the old on-click handler in config.jsonc silently did nothing.
set -uo pipefail

CUR=$(gsettings get org.gnome.desktop.interface clock-format 2>/dev/null | tr -d "'\"")

if [[ "$CUR" == "24h" ]]; then
    gsettings set org.gnome.desktop.interface clock-format 12h
else
    gsettings set org.gnome.desktop.interface clock-format 24h
fi

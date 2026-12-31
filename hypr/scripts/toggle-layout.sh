#!/usr/bin/env bash
#
# Toggle the keyboard layout between qwerty (us) and azerty (fr).
# us is the default set in the config; this only switches at runtime.
#
set -uo pipefail

CUR=$(hyprctl getoption input:kb_layout 2>/dev/null | head -1 | sed 's/^str: //')
case "$CUR" in
    fr) NEW="us" ;;
    us) NEW="fr" ;;
    *)  NEW="us" ;;
esac

hyprctl eval "hl.config({ input = { kb_layout = \"$NEW\" } })" >/dev/null 2>&1
hyprctl notify 0 2000 "0xFFFFFFFF" "keyboard layout" "$NEW" >/dev/null 2>&1 || true
echo "$NEW"

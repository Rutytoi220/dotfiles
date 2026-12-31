#!/usr/bin/env bash
# The keyboard layout indicator for the waybar ("us" / "fr").
set -uo pipefail

hyprctl getoption input:kb_layout 2>/dev/null | head -1 | sed 's/^str: //'

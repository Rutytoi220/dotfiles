#!/usr/bin/env bash
#
# Emoji picker using bemoji + wofi + wtype
#
set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"
export BEMOJI_PICKER_CMD="wofi --dmenu --prompt 'Emoji' --style=$HOME/.config/hypr/scripts/wofi-theme.css --normal-window --location center"

# -t simulates typing with wtype, -c copies to clipboard with wl-copy
exec bemoji -t -c

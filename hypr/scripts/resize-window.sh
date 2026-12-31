#!/usr/bin/env bash
#
# Resize the focused window by a delta.
#
#   resize-window.sh <dx> <dy>
#
set -uo pipefail

DX="${1:-0}"
DY="${2:-0}"

exec hyprctl dispatch "hl.dsp.window.resize({ x = ${DX}, y = ${DY}, relative = true })" >/dev/null 2>&1

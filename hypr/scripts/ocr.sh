#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Select region using keyboard (HJKL / m) or mouse (2-click or drag)
GEOM=$("$SCRIPT_DIR/region-select.py") || exit 0

[ -z "$GEOM" ] && exit 0

TEXT=$(grim -g "$GEOM" - | tesseract - - -l eng+fra 2>/dev/null)

if [ -n "$TEXT" ]; then
    printf '%s' "$TEXT" | wl-copy
    hyprctl notify 1 3000 "0xFF8C52FF" "OCR: Copied text to clipboard" >/dev/null 2>&1 || true
else
    hyprctl notify 0 3000 "0xFFFF5555" "OCR: No text detected" >/dev/null 2>&1 || true
fi

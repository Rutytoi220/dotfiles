#!/usr/bin/env bash
#
# Opened from the clipboard picker (ctrl-o): shows one cliphist entry in a
# floating kitty window, full size. Images are drawn with icat; text is paged
# with less.
#
# Usage: cliphist-view.sh <cliphist-id>
set -uo pipefail

CLIPHIST="$HOME/.local/bin/cliphist"
CACHE_DIR="${XDG_RUNTIME_DIR:-/tmp}/cliphist-preview"

id=${1:-}
[[ "$id" =~ ^[0-9]+$ ]] || exit 0

mkdir -p "$CACHE_DIR" 2>/dev/null
file="$CACHE_DIR/$id"
if [[ ! -s "$file" ]]; then
    "$CLIPHIST" decode "$id" >"$file" 2>/dev/null || { rm -f "$file"; exit 0; }
fi

mime=$(file -b --mime-type "$file" 2>/dev/null)

case "$mime" in
    image/*)
        kitty --class cliphist-view --title "Clipboard image" \
            -o background_opacity=0.95 \
            -o background='#1e1e2e' \
            -e bash -c '
                file=$1
                printf "press any key to close\n\n"
                cols=$(tput cols); lines=$(tput lines)
                kitty +kitten icat --clear --transfer-mode=memory --stdin=no \
                    --scale-up --place="$((cols - 2))x$((lines - 4))@1x1" "$file"
                read -rn1 -s _ < /dev/tty
            ' _ "$file" >/dev/null 2>&1 &
        ;;
    text/*)
        kitty --class cliphist-view --title "Clipboard text" \
            -o background_opacity=0.95 \
            -o background='#1e1e2e' \
            -e less -R "$file" >/dev/null 2>&1 &
        ;;
esac

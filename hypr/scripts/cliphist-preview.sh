#!/usr/bin/env bash
#
# fzf --preview command for the clipboard picker: renders the highlighted
# cliphist entry. Images are drawn through kitty's icat kitten, text clips are
# printed as text.
#
# Usage: cliphist-preview.sh <cliphist-id>
set -uo pipefail

CLIPHIST="$HOME/.local/bin/cliphist"
CACHE_DIR="${XDG_RUNTIME_DIR:-/tmp}/cliphist-preview"

id=${1:-}
[[ "$id" =~ ^[0-9]+$ ]] || exit 0

mkdir -p "$CACHE_DIR" 2>/dev/null
file="$CACHE_DIR/$id"

if [[ ! -s "$file" ]]; then
    # keep the runtime cache from accumulating across days of use
    find "$CACHE_DIR" -type f -mmin +120 -delete 2>/dev/null
    "$CLIPHIST" decode "$id" >"$file" 2>/dev/null || { rm -f "$file"; exit 0; }
fi

mime=$(file -b --mime-type "$file" 2>/dev/null)

case "$mime" in
    image/*)
        cols=${FZF_PREVIEW_COLUMNS:-80}
        lines=${FZF_PREVIEW_LINES:-24}
        ((cols > 2)) && cols=$((cols - 2))
        ((lines > 2)) && lines=$((lines - 2))
        exec kitty +kitten icat --unicode-placeholder --clear \
            --transfer-mode=memory --stdin=no --scale-up \
            --place="${cols}x${lines}@0x0" "$file"
        ;;
esac

if [[ "$mime" == text/* || "$mime" == application/json || "$mime" == application/xml ]]; then
    head -c 20000 "$file" \
        | sed -e 's/\x1b\[[0-9;?]*[a-zA-Z]//g' -e 's/\t/    /g' \
        | cat -v
else
    size=$(du -h "$file" 2>/dev/null | cut -f1)
    printf 'binary clip\n\n  type: %s\n  size: %s\n\nctrl-o: open it full size\n' \
        "${mime:-unknown}" "${size:-?}"
fi

#!/usr/bin/env bash
#
# Runs inside the floating kitty window opened by clipboard-picker.sh.
# Shows cliphist entries in fzf with a live image/text preview and writes the
# chosen cliphist id to the result file.
#
# Usage: clipboard-picker-tui.sh <result-file> <done-file>
set -uo pipefail

CLIPHIST="$HOME/.local/bin/cliphist"
PREVIEW="$HOME/.config/hypr/scripts/cliphist-preview.sh"

result=${1:?result file required}
done_file=${2:?done file required}

cleanup() { touch -- "$done_file" 2>/dev/null; }
trap cleanup EXIT

LIST=$("$CLIPHIST" list 2>/dev/null)
[[ -n "$LIST" ]] || exit 0

selection=$(
    printf '%s\n' "$LIST" | fzf \
        --delimiter='\t' \
        --with-nth=2.. \
        --no-sort \
        --no-multi \
        --reverse \
        --cycle \
        --height=100% \
        --border=rounded \
        --border-label=' Clipboard history ' \
        --border-label-pos=3 \
        --info=inline \
        --pointer='▶' \
        --prompt='  search > ' \
        --header='enter: copy   ctrl-o: view   esc: cancel' \
        --preview="$PREVIEW {1}" \
        --bind='ctrl-o:execute-silent($HOME/.config/hypr/scripts/cliphist-view.sh {1})' \
        --preview-window='right:60%' \
        --color='fg:#cdd6f4,bg:#1e1e2e,hl:#f38ba8,fg+:#ffffff,bg+:#313244,hl+:#f38ba8,info:#cba6f7,prompt:#cba6f7,pointer:#89b4fa,marker:#a6e3a1,spinner:#cba6f7,header:#6c7086,border:#cba6f7,gutter:#1e1e2e'
)

if [[ -n "$selection" ]]; then
    printf '%s\n' "${selection%%$'\t'*}" >"$result"
fi

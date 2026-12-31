#!/usr/bin/env bash
set -euo pipefail

# Arguments from xdg-desktop-portal-termfilechooser:
# $1: multiple (0 or 1)
# $2: directory (0 or 1)
# $3: writing / save mode (0 or 1)
# $4: suggested path (file or dir path)
# $5: output file path
if [ -n "${5:-}" ]; then
    multiple="$1"
    directory="$2"
    writing="$3"
    suggested_path="${4:-$HOME}"
    out="$5"
else
    multiple="${1:-0}"
    directory="0"
    writing="0"
    out="${2:-/tmp/termfilechooser.portal}"
    suggested_path="${3:-$HOME}"
fi

# Determine starting directory and suggested filename
suggested_filename=""
if [ -n "$suggested_path" ]; then
    if [ -d "$suggested_path" ]; then
        target_dir="$suggested_path"
    else
        target_dir="$(dirname "$suggested_path")"
        suggested_filename="$(basename "$suggested_path")"
    fi
else
    target_dir="$HOME"
fi

if [ -z "$target_dir" ] || [ ! -d "$target_dir" ]; then
    target_dir="$HOME"
fi

if [ "$writing" = "1" ] && [ -z "$suggested_filename" ]; then
    suggested_filename="download"
fi

temp_chosen="$(mktemp)"
temp_cwd="$(mktemp)"

# Launch yazi with chooser-file and cwd tracking
yazi --chooser-file="$temp_chosen" --cwd-file="$temp_cwd" "$target_dir"

final_selection=""

if [ -s "$temp_chosen" ]; then
    if [ "$multiple" = "1" ] && [ "$writing" != "1" ]; then
        final_selection="$(cat "$temp_chosen")"
    else
        chosen="$(head -n 1 "$temp_chosen")"
        if [ "$writing" = "1" ]; then
            if [ -d "$chosen" ]; then
                # User pressed Enter on a directory -> save into this directory
                final_selection="$chosen/$suggested_filename"
            else
                # User selected an existing file -> overwrite / save as that file
                final_selection="$chosen"
            fi
        else
            final_selection="$chosen"
        fi
    fi
elif [ "$writing" = "1" ] && [ -s "$temp_cwd" ]; then
    # User navigated into a directory with 'l' and exited with 'q'
    cwd="$(cat "$temp_cwd")"
    if [ -d "$cwd" ]; then
        echo ""
        echo "Selected folder: $cwd"
        if [ -t 0 ]; then
            read -e -p "Save as (Enter to confirm, Ctrl+C to cancel): " -i "$suggested_filename" user_filename || user_filename=""
            if [ -n "$user_filename" ]; then
                final_selection="$cwd/$user_filename"
            fi
        else
            final_selection="$cwd/$suggested_filename"
        fi
    fi
elif [ "$directory" = "1" ] && [ -s "$temp_cwd" ]; then
    # Directory picker fallback to cwd if navigated and quit
    final_selection="$(cat "$temp_cwd")"
fi

if [ -n "$final_selection" ]; then
    echo "$final_selection" > "$out"
fi

rm -f "$temp_chosen" "$temp_cwd"

#!/usr/bin/env bash
#
# Wallpaper switcher - pick a wallpaper from ~/Pictures/Wallpapers and apply it
# with a cross-fade.
#
# The picker is a small GTK4 app (wallpaper-picker.py) that shows a grid of
# wallpaper thumbnails; wofi is used as a fallback.  The wallpaper itself is
# painted by hypr-wallpaperd, a zwlr_layer_shell background layer, because no
# wallpaper daemon is installed on this system.  If a real daemon (swww,
# hyprpaper, swaybg, feh, matugen) is available it is used instead.
#
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WALLDIR="${1:-$HOME/Pictures/Wallpapers}"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/hypr-wallpapers"
INDEX="$CACHE/index.tsv"
THEME="$SCRIPT_DIR/wofi-wallpaper.css"

if [[ ! -d "$WALLDIR" ]]; then
    echo "wallpaper-switcher: no such directory: $WALLDIR" >&2
    exit 1
fi

mkdir -p "$CACHE/thumbs"

# --- pick -------------------------------------------------------------------
ORIGINAL=""

if [[ -x "$HOME/.local/bin/wallpaper-picker" ]]; then
    # native Rust GTK4 picker (instant launch, same obsidian + purple vibe)
    ORIGINAL="$("$HOME/.local/bin/wallpaper-picker" "$WALLDIR" 2>/dev/null)"
elif [[ -x "$SCRIPT_DIR/wallpaper-picker.py" ]]; then
    # fallback: GTK4 Python grid picker
    ORIGINAL="$(python3 "$SCRIPT_DIR/wallpaper-picker.py" "$WALLDIR" 2>/dev/null)"
else
    # fallback: wofi with image previews
    if ! python3 "$SCRIPT_DIR/wallpaper_thumbnails.py" "$WALLDIR" "$CACHE" >/dev/null 2>&1; then
        echo "wallpaper-switcher: thumbnail generation failed" >&2
        exit 1
    fi
    [[ -s "$INDEX" ]] || { echo "wallpaper-switcher: no wallpapers found" >&2; exit 1; }

    ENTRIES=()
    while IFS=$'\t' read -r thumb _src; do
        ENTRIES+=("img:$thumb")
    done < "$INDEX"

    CHOICE="$(printf '%s\n' "${ENTRIES[@]}" | wofi \
        --show=dmenu \
        --allow-images \
        --normal-window \
        --gtk-dark \
        --prompt="wallpaper" \
        --cache-file="$CACHE/wofi-cache" \
        --style="$SCRIPT_DIR/wofi-theme.css" 2>/dev/null)"

    [[ -z "$CHOICE" ]] && exit 0
    CHOICE="${CHOICE#img:}"
    ORIGINAL="$(awk -F'\t' -v t="$CHOICE" '$1 == t { print $2; exit }' "$INDEX")"
fi

[[ -z "$ORIGINAL" ]] && exit 0
[[ -f "$ORIGINAL" ]] || { echo "wallpaper-switcher: $ORIGINAL vanished" >&2; exit 1; }

# --- apply ------------------------------------------------------------------
apply() {
    local img="$1"

    # a real wallpaper daemon, if one is installed, is preferred
    if command -v swww >/dev/null; then
        swww img --transition-fade 30 "$img" && return 0
    fi
    if command -v hyprpaper >/dev/null; then
        hyprctl hyprpaper preload "$img" >/dev/null 2>&1
        hyprctl hyprpaper reload "$img" >/dev/null 2>&1 && return 0
    fi
    if command -v swaybg >/dev/null; then
        pkill -x swaybg 2>/dev/null
        setsid swaybg -m -i "$img" >/dev/null 2>&1 &
        return 0
    fi
    if command -v feh >/dev/null; then
        feh --bg-fill "$img" && return 0
    fi
    if command -v matugen >/dev/null; then
        matugen image "$img" && return 0
    fi

    # fallback: our own layer-shell wallpaper (cross-fades)
    if [[ -x "$HOME/.local/bin/hypr-wallpaperd" ]]; then
        setsid "$HOME/.local/bin/hypr-wallpaperd" "$img" >/dev/null 2>&1 &
        return 0
    fi

    echo "wallpaper-switcher: no wallpaper backend available" >&2
    return 1
}

apply "$ORIGINAL"

# Dynamically re-theme Hyprland, Waybar, Mako, Kitty, picker, and screenshot tool
if [[ -x "$SCRIPT_DIR/theme-sync.py" ]]; then
    python3 "$SCRIPT_DIR/theme-sync.py" "$ORIGINAL" >/dev/null 2>&1 &
fi

# Keep Plymouth cryptlvm/limine-luks boot wallpaper synced at 1440p (runs in background)
(
    tmp="$(mktemp /tmp/luks-bg-XXXXXX.png)" || exit 0
    trap 'rm -f "$tmp"' EXIT
    magick "$ORIGINAL" \
        -resize 2560x1440^ \
        -gravity center \
        -extent 2560x1440 \
        -alpha off \
        -strip \
        "PNG24:$tmp" || exit 0
    theme_dir="/usr/share/plymouth/themes/limine-luks"
    pkexec bash -c "install -m 644 '$tmp' '$theme_dir/background.png' && install -m 644 '$tmp' '$theme_dir/background-tile.png' && mkinitcpio -P" \
        && command -v notify-send >/dev/null \
        && notify-send -a "Wallpaper" -t 3000 "LUKS boot wallpaper updated" "$(basename "$ORIGINAL") (2560x1440)" \
        || true
) >/dev/null 2>&1 &

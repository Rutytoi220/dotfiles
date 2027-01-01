#!/usr/bin/env bash
#
# One-command installer for Rutytoi220's Arch + Hyprland dotfiles.
#
# Usage:
#   ./install.sh                  # Interactive: check & install missing packages + link configs
#   ./install.sh --yes            # Non-interactive
#   ./install.sh --dry-run        # Preview actions without changing anything
#   ./install.sh --skip-pkgs      # Only link/copy configs (skip pacman/AUR)
#   ./install.sh --copy           # Copy files instead of symlinking
#
# Remote one-liner (after pushing install.sh):
#   bash <(curl -fsSL https://raw.githubusercontent.com/Rutytoi220/dotfiles/main/install.sh)
#
set -euo pipefail

REPO_URL="${DOTFILES_REPO_URL:-https://github.com/Rutytoi220/dotfiles.git}"
DEFAULT_CLONE_DIR="${DOTFILES_DIR:-$HOME/.local/share/dotfiles}"

DRY_RUN=0
SKIP_PKGS=0
ASSUME_YES=0
COPY_MODE=0

for arg in "$@"; do
    case "$arg" in
        --dry-run)   DRY_RUN=1 ;;
        --skip-pkgs) SKIP_PKGS=1 ;;
        -y|--yes)    ASSUME_YES=1 ;;
        --copy)      COPY_MODE=1 ;;
        -h|--help)
            sed -n '2,14p' "$0"
            exit 0
            ;;
        *)
            echo "Unknown option: $arg (try --help)" >&2
            exit 1
            ;;
    esac
done

c_bold=$'\033[1m'
c_purple=$'\033[38;2;168;128;255m'
c_green=$'\033[38;2;80;250;123m'
c_yellow=$'\033[38;2;241;250;140m'
c_red=$'\033[38;2;255;85;85m'
c_reset=$'\033[0m'

log()  { printf "%s==>%s %s\n" "$c_purple$c_bold" "$c_reset" "$*"; }
ok()   { printf "%s[ok]%s %s\n" "$c_green" "$c_reset" "$*"; }
warn() { printf "%s[!!]%s %s\n" "$c_yellow" "$c_reset" "$*"; }
err()  { printf "%s[xx]%s %s\n" "$c_red" "$c_reset" "$*" >&2; }

run() {
    if [[ "$DRY_RUN" -eq 1 ]]; then
        printf "%s[dry-run]%s %s\n" "$c_yellow" "$c_reset" "$*"
    else
        "$@"
    fi
}

confirm() {
    local prompt="$1"
    if [[ "$ASSUME_YES" -eq 1 || "$DRY_RUN" -eq 1 ]]; then
        return 0
    fi
    if [[ ! -t 0 ]]; then
        return 1
    fi
    local reply
    read -r -p "$prompt [Y/n] " reply
    [[ -z "$reply" || "$reply" =~ ^[Yy] ]]
}

# Resolve repo directory (local checkout or clone when piped via curl)
SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi

if [[ -n "$SCRIPT_DIR" && -d "$SCRIPT_DIR/hypr" && -d "$SCRIPT_DIR/waybar" ]]; then
    DOTFILES_ROOT="$SCRIPT_DIR"
    log "Using local dotfiles checkout: $DOTFILES_ROOT"
else
    if ! command -v git >/dev/null 2>&1; then
        err "git is required to clone $REPO_URL"
        exit 1
    fi
    if [[ -d "$DEFAULT_CLONE_DIR/.git" ]]; then
        log "Updating existing dotfiles repo at $DEFAULT_CLONE_DIR"
        run git -C "$DEFAULT_CLONE_DIR" pull --ff-only
    else
        log "Cloning $REPO_URL -> $DEFAULT_CLONE_DIR"
        run git clone "$REPO_URL" "$DEFAULT_CLONE_DIR"
    fi
    DOTFILES_ROOT="$DEFAULT_CLONE_DIR"
fi

# Packages expected by these dotfiles (official Arch repos)
PACMAN_PKGS=(
    # Core desktop & compositor
    hyprland
    hyprlock
    hyprsunset
    xdg-desktop-portal
    xdg-desktop-portal-hyprland
    xdg-desktop-portal-gtk
    waybar
    rofi
    mako
    dunst
    # Terminal, shell & prompt
    kitty
    zsh
    zsh-autosuggestions
    zsh-syntax-highlighting
    zsh-completions
    zellij
    starship
    neovim
    # Utils & media
    btop
    cava
    zathura
    pipewire
    wireplumber
    wl-clipboard
    grim
    slurp
    libnotify
    playerctl
    brightnessctl
    networkmanager
    bluez
    bluez-utils
    python
    # GTK / Qt theming
    gtk3
    gtk4
    qt6ct
    adw-gtk-theme
    papirus-icon-theme
)

if [[ "$SKIP_PKGS" -eq 0 ]]; then
    if command -v pacman >/dev/null 2>&1; then
        log "Checking installed packages via pacman..."
        MISSING_PKGS=()
        for pkg in "${PACMAN_PKGS[@]}"; do
            if pacman -Qi "$pkg" >/dev/null 2>&1; then
                ok "$pkg"
            else
                MISSING_PKGS+=("$pkg")
                warn "missing: $pkg"
            fi
        done

        if [[ "${#MISSING_PKGS[@]}" -gt 0 ]]; then
            echo ""
            log "Missing ${#MISSING_PKGS[@]} package(s): ${MISSING_PKGS[*]}"
            if confirm "Install missing packages with sudo pacman -S --needed?"; then
                run sudo pacman -S --needed "${MISSING_PKGS[@]}"
            else
                warn "Skipped package installation."
            fi
        else
            ok "All tracked pacman packages are already installed."
        fi
    else
        warn "pacman not found (non-Arch system) — skipping package checks."
    fi
else
    log "Skipping package checks (--skip-pkgs)."
fi

# Link or copy dotfiles into ~/.config
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
run mkdir -p "$CONFIG_DIR"

TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
REAL_ROOT="$(cd "$DOTFILES_ROOT" && pwd -P)"
REAL_CONFIG="$(cd "$CONFIG_DIR" && pwd -P 2>/dev/null || printf '%s' "$CONFIG_DIR")"

install_entry() {
    local src="$1"
    local dst="$2"

    # Skip if the repo itself IS ~/.config
    if [[ "$REAL_ROOT" == "$REAL_CONFIG" && "$(dirname "$src")" == "$REAL_ROOT" ]]; then
        return 0
    fi

    if [[ -L "$dst" && "$(readlink -f "$dst" 2>/dev/null || true)" == "$(readlink -f "$src" 2>/dev/null || true)" ]]; then
        ok "already linked: $dst"
        return 0
    fi

    if [[ -e "$dst" || -L "$dst" ]]; then
        local backup="${dst}.bak.${TIMESTAMP}"
        warn "backing up existing $dst -> $backup"
        run mv "$dst" "$backup"
    fi

    if [[ "$COPY_MODE" -eq 1 ]]; then
        run cp -a "$src" "$dst"
        ok "copied: $dst"
    else
        run ln -s "$src" "$dst"
        ok "linked: $dst -> $src"
    fi
}

log "Installing dotfiles into $CONFIG_DIR..."
CONFIG_ENTRIES=(
    btop
    cava
    chess-tui
    dunst
    environment.d
    gtk-3.0
    gtk-4.0
    hypr
    kitty
    klang
    mako
    mimeapps.list
    nvim
    opencode
    pipewire
    rofi
    rofi-rbw.rc
    shaztui
    starship.toml
    sunshine
    systemd
    waybar
    wireplumber
    xdg-desktop-portal
    xdg-desktop-portal-termfilechooser
    xkb
    xsettingsd
    zathura
)

for entry in "${CONFIG_ENTRIES[@]}"; do
    if [[ -e "$DOTFILES_ROOT/$entry" ]]; then
        install_entry "$DOTFILES_ROOT/$entry" "$CONFIG_DIR/$entry"
    fi
done

# Shell dotfiles in $HOME
if [[ -f "$DOTFILES_ROOT/shell/bashrc" ]]; then
    install_entry "$DOTFILES_ROOT/shell/bashrc" "$HOME/.bashrc"
fi
if [[ -f "$DOTFILES_ROOT/shell/bash_profile" ]]; then
    install_entry "$DOTFILES_ROOT/shell/bash_profile" "$HOME/.bash_profile"
fi

# Make sure helper scripts are executable
for glob in "$CONFIG_DIR/hypr/scripts/"*.sh "$CONFIG_DIR/hypr/scripts/"*.py "$CONFIG_DIR/waybar/"*.sh; do
    if [[ -f "$glob" ]]; then
        run chmod +x "$glob"
    fi
done

# Reload running desktop components if inside a Hyprland session
if [[ "$DRY_RUN" -eq 0 && -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
    if command -v hyprctl >/dev/null 2>&1; then
        log "Reloading Hyprland..."
        hyprctl reload >/dev/null 2>&1 && ok "Hyprland reloaded" || warn "hyprctl reload failed"
    fi
fi

echo ""
ok "Done! Log out/in (or restart waybar/kitty) so all changes take effect."

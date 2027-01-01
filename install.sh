#!/usr/bin/env bash
#
# One-command, multi-distro, hardware-aware installer for Rutytoi220's Hyprland dotfiles.
#
# Usage:
#   ./install.sh                  # Interactive: detect distro/GPU, install missing pkgs, link configs
#   ./install.sh --yes            # Non-interactive
#   ./install.sh --dry-run        # Preview actions without changing anything
#   ./install.sh --skip-pkgs      # Only link/copy configs & generate GPU config (skip pkg manager)
#   ./install.sh --copy           # Copy files instead of symlinking
#
# Remote one-liner:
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

# ---------------------------------------------------------------------------
# 1. Resolve repo directory (local checkout or clone when piped via curl)
# ---------------------------------------------------------------------------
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

# ---------------------------------------------------------------------------
# 2. Detect OS / Distro & Package Manager
# ---------------------------------------------------------------------------
DISTRO_NAME="Unknown Linux"
if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    DISTRO_NAME="$(. /etc/os-release && printf '%s' "${PRETTY_NAME:-${NAME:-Unknown Linux}}")"
fi

PKG_MGR="none"
if command -v pacman >/dev/null 2>&1; then
    PKG_MGR="pacman"
elif command -v apt-get >/dev/null 2>&1; then
    PKG_MGR="apt"
elif command -v dnf >/dev/null 2>&1; then
    PKG_MGR="dnf"
elif command -v zypper >/dev/null 2>&1; then
    PKG_MGR="zypper"
elif command -v xbps-install >/dev/null 2>&1; then
    PKG_MGR="xbps"
elif command -v apk >/dev/null 2>&1; then
    PKG_MGR="apk"
fi

log "Detected system: $DISTRO_NAME (pkg manager: $PKG_MGR)"

# ---------------------------------------------------------------------------
# 3. Detect GPU Hardware & Connected Monitors
# ---------------------------------------------------------------------------
IGPU_CARD=""
DGPU_NVIDIA=""
GPU_LIST=()

for dev in /sys/class/drm/card[0-9]*; do
    [[ -d "$dev/device" && -r "$dev/device/vendor" ]] || continue
    [[ "$(basename "$dev")" == *-* ]] && continue
    vendor="$(cat "$dev/device/vendor" 2>/dev/null || true)"
    card_name="$(basename "$dev")"
    card_path="/dev/dri/$card_name"
    case "$vendor" in
        0x8086)
            GPU_LIST+=("Intel ($card_name)")
            [[ -z "$IGPU_CARD" ]] && IGPU_CARD="$card_path"
            ;;
        0x1002)
            GPU_LIST+=("AMD ($card_name)")
            [[ -z "$IGPU_CARD" ]] && IGPU_CARD="$card_path"
            ;;
        0x10de)
            GPU_LIST+=("NVIDIA ($card_name)")
            [[ -z "$DGPU_NVIDIA" ]] && DGPU_NVIDIA="$card_path"
            ;;
        *)
            GPU_LIST+=("Other/$vendor ($card_name)")
            ;;
    esac
done

CONNECTED_MONS=()
for st in /sys/class/drm/card*-*/status; do
    [[ -r "$st" ]] || continue
    if [[ "$(cat "$st" 2>/dev/null)" == "connected" ]]; then
        mon="$(basename "$(dirname "$st")" | sed 's/^card[0-9]*-//')"
        CONNECTED_MONS+=("$mon")
    fi
done

if [[ "${#GPU_LIST[@]}" -gt 0 ]]; then
    ok "GPUs detected: ${GPU_LIST[*]}"
else
    warn "No DRM GPUs detected under /sys/class/drm (headless/container?)"
fi
if [[ "${#CONNECTED_MONS[@]}" -gt 0 ]]; then
    ok "Connected outputs: ${CONNECTED_MONS[*]}"
fi

# ---------------------------------------------------------------------------
# 4. Install Missing Packages (Any Distro)
# ---------------------------------------------------------------------------
install_packages() {
    case "$PKG_MGR" in
        pacman)
            local pkgs=(
                hyprland hyprlock hyprsunset
                xdg-desktop-portal xdg-desktop-portal-hyprland xdg-desktop-portal-gtk
                waybar rofi mako dunst
                kitty zsh zsh-autosuggestions zsh-syntax-highlighting zsh-completions zellij starship neovim
                btop cava zathura pipewire wireplumber
                wl-clipboard grim slurp libnotify playerctl brightnessctl
                networkmanager bluez bluez-utils python
                gtk3 gtk4 qt6ct adw-gtk-theme papirus-icon-theme
            )
            local missing=()
            for p in "${pkgs[@]}"; do
                if pacman -Qi "$p" >/dev/null 2>&1; then
                    ok "$p"
                else
                    missing+=("$p")
                    warn "missing: $p"
                fi
            done
            if [[ "${#missing[@]}" -gt 0 ]]; then
                log "Missing ${#missing[@]} package(s): ${missing[*]}"
                if confirm "Install missing packages with sudo pacman -S --needed?"; then
                    run sudo pacman -S --needed "${missing[@]}"
                fi
            else
                ok "All tracked pacman packages are already installed."
            fi
            ;;
        apt)
            local pkgs=(
                hyprland waybar rofi mako-notifier dunst
                kitty zsh zsh-autosuggestions zsh-syntax-highlighting neovim
                btop cava zathura pipewire wireplumber
                wl-clipboard grim slurp libnotify-bin playerctl brightnessctl
                network-manager bluez python3 qt6ct papirus-icon-theme
            )
            log "Checking/installing packages via apt-get (unavailable names are skipped)..."
            if confirm "Install dotfiles packages via sudo apt-get install?"; then
                local avail=()
                for p in "${pkgs[@]}"; do
                    if apt-cache show "$p" >/dev/null 2>&1; then
                        avail+=("$p")
                    else
                        warn "not in apt repos: $p"
                    fi
                done
                [[ "${#avail[@]}" -gt 0 ]] && run sudo apt-get install -y "${avail[@]}"
            fi
            ;;
        dnf)
            local pkgs=(
                hyprland hyprlock waybar rofi mako dunst
                kitty zsh zsh-autosuggestions zsh-syntax-highlighting neovim
                btop cava zathura pipewire wireplumber
                wl-clipboard grim slurp libnotify playerctl brightnessctl
                NetworkManager bluez python3 qt6ct papirus-icon-theme
            )
            if confirm "Install dotfiles packages via sudo dnf install --skip-unavailable?"; then
                run sudo dnf install -y --skip-unavailable "${pkgs[@]}"
            fi
            ;;
        zypper)
            local pkgs=(
                hyprland waybar rofi mako dunst
                kitty zsh zsh-autosuggestions zsh-syntax-highlighting neovim
                btop cava zathura pipewire wireplumber
                wl-clipboard grim slurp libnotify-tools playerctl brightnessctl
                NetworkManager bluez python3 qt6ct papirus-icon-theme
            )
            if confirm "Install dotfiles packages via sudo zypper install?"; then
                run sudo zypper install -y "${pkgs[@]}"
            fi
            ;;
        xbps)
            local pkgs=(
                hyprland waybar rofi mako dunst
                kitty zsh zsh-autosuggestions zsh-syntax-highlighting neovim
                btop cava zathura pipewire wireplumber
                wl-clipboard grim slurp libnotify playerctl brightnessctl
                NetworkManager bluez python3 qt6ct papirus-icon-theme
            )
            if confirm "Install dotfiles packages via sudo xbps-install -Sy?"; then
                run sudo xbps-install -Sy "${pkgs[@]}"
            fi
            ;;
        apk)
            local pkgs=(
                hyprland waybar rofi mako dunst
                kitty zsh zsh-autosuggestions zsh-syntax-highlighting neovim
                btop cava zathura pipewire wireplumber
                wl-clipboard grim slurp libnotify playerctl brightnessctl
                networkmanager bluez python3 qt6ct papirus-icon-theme
            )
            if confirm "Install dotfiles packages via sudo apk add?"; then
                run sudo apk add "${pkgs[@]}"
            fi
            ;;
        *)
            warn "No supported package manager detected. Install manually: hyprland, waybar, rofi, kitty, zsh, starship, neovim, btop, cava, pipewire, wireplumber, wl-clipboard, grim, slurp, qt6ct."
            ;;
    esac
}

if [[ "$SKIP_PKGS" -eq 0 ]]; then
    install_packages
else
    log "Skipping package checks (--skip-pkgs)."
fi

# ---------------------------------------------------------------------------
# 5. Link or Copy Dotfiles Into ~/.config (with Timestamped Backups)
# ---------------------------------------------------------------------------
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
run mkdir -p "$CONFIG_DIR"

TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
REAL_ROOT="$(cd "$DOTFILES_ROOT" && pwd -P)"
REAL_CONFIG="$(cd "$CONFIG_DIR" && pwd -P 2>/dev/null || printf '%s' "$CONFIG_DIR")"

install_entry() {
    local src="$1"
    local dst="$2"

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

# ---------------------------------------------------------------------------
# 6. Auto-Generate Hardware-Aware GPU Config (NO hardcoded /home/rutytoi!)
# ---------------------------------------------------------------------------
ENV_DIR="$CONFIG_DIR/environment.d"
run mkdir -p "$ENV_DIR"
GPU_CONF="$ENV_DIR/10-hyprland-gpu.conf"

if [[ -n "$IGPU_CARD" && -n "$DGPU_NVIDIA" ]]; then
    log "Hybrid GPU detected (iGPU: $IGPU_CARD, NVIDIA dGPU: $DGPU_NVIDIA)"
    # Resolve stable /dev/dri/by-path symlink if available
    IGPU_TARGET="$IGPU_CARD"
    for bp in /dev/dri/by-path/*-card; do
        if [[ "$(readlink -f "$bp" 2>/dev/null || true)" == "$IGPU_CARD" ]]; then
            IGPU_TARGET="$bp"
            break
        fi
    done
    SYMLINK_PATH="$CONFIG_DIR/hypr/card-igpu"
    if [[ "$DRY_RUN" -eq 1 ]]; then
        warn "[dry-run] ln -sfn $IGPU_TARGET $SYMLINK_PATH"
        warn "[dry-run] write $GPU_CONF -> AQ_DRM_DEVICES=$SYMLINK_PATH"
    else
        ln -sfn "$IGPU_TARGET" "$SYMLINK_PATH"
        cat > "$GPU_CONF" <<EOF
# Auto-generated by install.sh for hybrid iGPU + NVIDIA hardware.
# Uses a colon-free symlink because Aquamarine splits AQ_DRM_DEVICES on ':'.
AQ_DRM_DEVICES=$SYMLINK_PATH
EOF
        ok "Configured hybrid iGPU mode: $GPU_CONF"
    fi
elif [[ -n "$DGPU_NVIDIA" ]]; then
    log "NVIDIA-only GPU detected ($DGPU_NVIDIA)"
    if [[ "$DRY_RUN" -eq 1 ]]; then
        warn "[dry-run] write NVIDIA Wayland env vars to $GPU_CONF"
    else
        cat > "$GPU_CONF" <<EOF
# Auto-generated by install.sh for NVIDIA-only hardware.
LIBVA_DRIVER_NAME=nvidia
__GLX_VENDOR_LIBRARY_NAME=nvidia
GBM_BACKEND=nvidia-drm
EOF
        ok "Configured NVIDIA-only Wayland mode: $GPU_CONF"
    fi
else
    log "Single non-NVIDIA GPU / VM detected — letting Hyprland auto-select GPU."
    if [[ "$DRY_RUN" -eq 1 ]]; then
        warn "[dry-run] write auto-select GPU config to $GPU_CONF"
    else
        cat > "$GPU_CONF" <<EOF
# Auto-generated by install.sh — Hyprland/Aquamarine auto-selects the GPU.
EOF
        ok "Configured auto-select GPU mode: $GPU_CONF"
    fi
fi

# Make sure helper scripts are executable
for glob in "$CONFIG_DIR/hypr/scripts/"*.sh "$CONFIG_DIR/hypr/scripts/"*.py "$CONFIG_DIR/waybar/"*.sh; do
    if [[ -f "$glob" ]]; then
        run chmod +x "$glob"
    fi
done

# Reload running Hyprland session if active
if [[ "$DRY_RUN" -eq 0 && -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
    if command -v hyprctl >/dev/null 2>&1; then
        log "Reloading Hyprland..."
        hyprctl reload >/dev/null 2>&1 && ok "Hyprland reloaded" || warn "hyprctl reload failed"
    fi
fi

echo ""
ok "Done! Log out/in (or restart waybar/kitty) so all changes take effect."

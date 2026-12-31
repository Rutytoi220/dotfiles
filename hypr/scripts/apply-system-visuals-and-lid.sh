#!/usr/bin/env bash
#
# Configure Lid Switch (prevent Bluetooth disconnect), install hyprlock & plymouth,
# and synchronize the Limine backdrop across SDDM and LUKS decryption.
#
# Usage:
#   sudo ~/.config/hypr/scripts/apply-system-visuals-and-lid.sh
#
set -euo pipefail

if [ "$EUID" -ne 0 ]; then
    echo "This script must be run as root (use sudo)." >&2
    exit 1
fi

REAL_USER="${SUDO_USER:-$(logname 2>/dev/null || echo "rutytoi")}"
REAL_HOME="$(getent passwd "$REAL_USER" | cut -d: -f6)"
BACKDROP="$REAL_HOME/.config/hypr/limine/backdrop.png"

echo "=== 1. PREVENT BLUETOOTH DISCONNECT ON LID CLOSE ==="
# Configure logind to ignore lid switch so the kernel does not suspend the system.
# Hyprland handles the lid switch by locking with hyprlock and turning off displays (dpms off).
mkdir -p /etc/systemd/logind.conf.d
cat > /etc/systemd/logind.conf.d/lid.conf << 'EOF'
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
EOF
echo "Created /etc/systemd/logind.conf.d/lid.conf"

# Tell logind to reload configuration
systemctl kill -s HUP systemd-logind 2>/dev/null || true
echo "Reloaded systemd-logind."

echo
echo "=== 2. INSTALL PACKAGES (HYPRLOCK, HYPRIDLE, PLYMOUTH & QT5-QUICKCONTROLS2) ==="
pacman -Sy --needed --noconfirm hyprlock hypridle plymouth hyprland hyprtoolkit qt5-quickcontrols2 qt5-declarative qt5-svg

echo
echo "=== 3. SYNC HYPRLOCK LOOK TO SDDM ==="
"$REAL_HOME/.config/hypr/scripts/sddm-theme.sh"

echo
echo "=== 4. CONFIGURE PLYMOUTH FOR LUKS (CRIPTVIM) WITH LIMINE BACKDROP ==="
THEMEDIR="/usr/share/plymouth/themes/limine-luks"
mkdir -p "$THEMEDIR"

# Copy all spinner assets (animations, throbbers, entry field, lock icon, etc.)
cp -a /usr/share/plymouth/themes/spinner/* "$THEMEDIR/" 2>/dev/null || true

# Install the Limine backdrop as background.png and background-tile.png
install -Dm644 "$BACKDROP" "$THEMEDIR/background-tile.png"
install -Dm644 "$BACKDROP" "$THEMEDIR/background.png"

# Remove watermark and box so only the clean backdrop and entry box render
rm -f "$THEMEDIR/box.png"
rm -f "$THEMEDIR/watermark.png"

cat > "$THEMEDIR/limine-luks.plymouth" << 'EOF'
[Plymouth Theme]
Name=Limine LUKS
Description=Seamless boot matching Limine
ModuleName=two-step

[two-step]
Font=JetBrainsMono Nerd Font 12
TitleFont=JetBrainsMono Nerd Font Bold 14
MonospaceFont=JetBrainsMono Nerd Font 12
ImageDir=/usr/share/plymouth/themes/limine-luks
DialogHorizontalAlignment=.5
DialogVerticalAlignment=.55
TitleHorizontalAlignment=.5
TitleVerticalAlignment=.55
HorizontalAlignment=.5
VerticalAlignment=.5
WatermarkHorizontalAlignment=.5
WatermarkVerticalAlignment=.96
Transition=none
TransitionDuration=0.0
BackgroundStartColor=0x1e1e2e
BackgroundEndColor=0x1e1e2e
ProgressBarBackgroundColor=0x606060
ProgressBarForegroundColor=0xffffff
DialogClearText=false
ShowProgress=false

[boot-up]
UseEndAnimation=false

[shutdown]
UseEndAnimation=false

[reboot]
UseEndAnimation=false
EOF

plymouth-set-default-theme limine-luks || true

# Update mkinitcpio.conf hooks to include plymouth (encrypt has native plymouth support)
if grep -q "plymouth-encrypt" /etc/mkinitcpio.conf; then
    sed -i 's/\bplymouth-encrypt\b/encrypt/' /etc/mkinitcpio.conf
    echo "Replaced plymouth-encrypt with encrypt in /etc/mkinitcpio.conf"
fi
if grep -q "udev" /etc/mkinitcpio.conf && ! grep -q "plymouth" /etc/mkinitcpio.conf; then
    sed -i 's/\budev\b/udev plymouth/' /etc/mkinitcpio.conf
    echo "Added plymouth hook after udev in /etc/mkinitcpio.conf"
fi

echo "Rebuilding initramfs..."
mkinitcpio -P

# Ensure limine.conf has 'quiet splash' in cmdline for seamless transition
if [ -f /boot/limine/limine.conf ]; then
    if ! grep -q "splash" /boot/limine/limine.conf; then
        echo "Adding quiet splash to /boot/limine/limine.conf..."
        sed -i 's/cmdline:\(.*\)/cmdline:\1 quiet splash/' /boot/limine/limine.conf
    fi
fi

echo
echo "=== ALL SYSTEM VISUALS & LID CONFIG APPLIED SUCCESSFULLY ==="
echo "1. Lid close will keep Nothing Ear (3) connected and lock via hyprlock."
echo "2. Boot sequence (Limine -> LUKS decrypt -> SDDM -> Desktop) now shares the unified Limine backdrop."
echo "3. SDDM login screen is now an exact visual replica of Hyprlock (large centered clock, sleek pill password box, no avatar/user box)."

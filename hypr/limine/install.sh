#!/usr/bin/env bash
#
# Install the nicer Limine boot menu.
#
#   sudo ~/.config/hypr/limine/install.sh
#
# The current config is backed up to /boot/limine/limine.conf.bak first.
#
set -euo pipefail

# sudo resets $HOME to /root, so resolve the *real* user's home
REAL_USER="${SUDO_USER:-$(id -un)}"
REAL_HOME="$(getent passwd "$REAL_USER" | cut -d: -f6)"
SRC="$REAL_HOME/.config/hypr/limine"
DST="/boot/limine"

[ -f "$SRC/limine.conf" ] || { echo "missing $SRC/limine.conf" >&2; exit 1; }

if [ -f "$DST/limine.conf" ] && [ ! -f "$DST/limine.conf.bak" ]; then
    echo "backing up the current $DST/limine.conf"
    cp -a "$DST/limine.conf" "$DST/limine.conf.bak"
fi

install -Dm644 "$SRC/limine.conf"   "$DST/limine.conf"
[ -f "$SRC/backdrop.png" ] && install -Dm644 "$SRC/backdrop.png" "$DST/backdrop.png"

echo "installed:"
ls -la "$DST"
echo
echo "done - reboot to see it."
echo "(if you want the old menu back later:  sudo ~/.config/hypr/limine/revert.sh)"

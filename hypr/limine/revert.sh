#!/usr/bin/env bash
#
# Restore the ORIGINAL Limine config (the one that was there before the
# personalised menu was installed).
#
#   sudo ~/.config/hypr/limine/revert.sh
#
set -euo pipefail

DST="/boot/limine"

if [ ! -f "$DST/limine.conf.bak" ]; then
    echo "no backup found at $DST/limine.conf.bak - nothing to revert" >&2
    exit 1
fi

cp -a "$DST/limine.conf.bak" "$DST/limine.conf"
echo "reverted to the original config:"
cat "$DST/limine.conf"

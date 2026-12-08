#!/usr/bin/env bash
#
# TLP settings for this laptop.
#
#   sudo ~/.config/hypr/scripts/tlp-configure.sh
#
# TLP 1.10 ships everything commented out and its defaults are aimed at
# desktops, so the battery side needs a bit of tuning:
#
#   * the EPP is the thing that actually matters on an intel_pstate machine
#     (it was stuck on balance_performance)
#   * PCIe ASPM in powersave on battery
#   * the nvidia driver is on TLP's runtime-PM denylist by default, which
#     keeps the RTX 4060 awake all the time
#
set -euo pipefail

CONF=/etc/tlp.conf
[ -f "$CONF" ] || { echo "no $CONF" >&2; exit 1; }

cp -a "$CONF" "$CONF.bak"

# drop the old values (commented or not) and append ours
strip() {
    local key="$1"
    sed -i -E "/^[[:space:]]*#?[[:space:]]*${key}=/d" "$CONF"
}

for key in CPU_ENERGY_PERF_POLICY_ON_AC CPU_ENERGY_PERF_POLICY_ON_BAT \
           PCIE_ASPM_ON_AC PCIE_ASPM_ON_BAT \
           RUNTIME_PM_ON_AC RUNTIME_PM_ON_BAT \
           RUNTIME_PM_DRIVER_DENYLIST \
           SOUND_POWER_SAVE_ON_BAT USB_AUTOSUSPEND; do
    strip "$key"
done

cat >> "$CONF" <<'EOF'

# --- added by tlp-configure.sh ------------------------------------------------

# on the charger
CPU_ENERGY_PERF_POLICY_ON_AC=balance_performance
PCIE_ASPM_ON_AC=default
RUNTIME_PM_ON_AC=on

# on battery
CPU_ENERGY_PERF_POLICY_ON_BAT=power
PCIE_ASPM_ON_BAT=powersave
RUNTIME_PM_ON_BAT=auto
SOUND_POWER_SAVE_ON_BAT=1
USB_AUTOSUSPEND=1

# the nvidia driver is on TLP's denylist by default, which keeps the dGPU
# from ever going to sleep
RUNTIME_PM_DRIVER_DENYLIST="amdgpu mei_me nouveau xhci_hcd"
EOF

echo "wrote the battery settings to $CONF (backup: $CONF.bak)"

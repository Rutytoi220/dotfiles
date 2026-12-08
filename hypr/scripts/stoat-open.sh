#!/usr/bin/env bash
# Open or reveal Stoat from a keybind / launcher.
#
# Stoat is single-instance and only loads its web UI once. A window whose
# title is still "stoat-desktop" (Electron's default) never loaded the page;
# in that case restart it, otherwise just show and focus the existing window.

get_title() {
    hyprctl clients -j 2>/dev/null \
        | jq -r '.[] | select(.class == "stoat-desktop") | .title' 2>/dev/null \
        | head -n1
}

title="$(get_title)"

# Stuck on the default title => the page failed to load. Restart it.
if [ "$title" = "stoat-desktop" ]; then
    pkill -u "$USER" -f '/usr/lib/stoat-desktop/app\.asar' 2>/dev/null
    sleep 1
    title=""
fi

# Not running (or just restarted): cold start it.
if [ -z "$title" ]; then
    stoat-desktop >/dev/null 2>&1 &
    sleep 1
fi

# Ask the running instance to show/restore itself (no-op if already visible;
# this is what turns a tray-hidden window back on).
stoat-desktop >/dev/null 2>&1 &
sleep 0.3

# Focus it, switching to its monitor/workspace if it lives elsewhere.
hyprctl dispatch focuswindow 'class:^(stoat-desktop)$' >/dev/null 2>&1

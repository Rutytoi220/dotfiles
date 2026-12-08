#!/usr/bin/env bash
# The bluetooth indicator for the waybar.
#
# The built-in bluetooth module wants the device's app icon, and logs an error
# for every device that does not have one, so this just prints a glyph.
#
# U+F294 is the plain Bluetooth rune; U+F293 is the same logo inside a filled
# circle, which turned into a white disk when enlarged.  16pt matches the
# ethernet and wifi icons (and keeps the bar at 32px - 17pt made the label
# 31px tall and waybar grew the bar to 33px).
set -uo pipefail

printf '<span font="JetBrainsMono Nerd Font 16">\uf294</span>'

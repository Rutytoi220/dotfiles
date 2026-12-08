#!/usr/bin/env python3
"""Hold an image on the Wayland clipboard.

The clipboard only exists as long as the process that owns it lives, so this
has to keep running in the background.
"""
import os
import sys

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GdkPixbuf, GLib, Gtk  # noqa: E402

PATH = sys.argv[1]
RUNDIR = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
PIDFILE = os.path.join(RUNDIR, "hypr-clipboard-image.pid")

# drop the previous owner, otherwise the old image would stay on the clipboard
try:
    with open(PIDFILE) as f:
        old = int(f.read().strip())
    if old > 1 and old != os.getpid():
        os.kill(old, 15)
except (OSError, ValueError):
    pass

try:
    pixbuf = GdkPixbuf.Pixbuf.new_from_file(PATH)
except GLib.Error as e:
    print("clipboard-image: %s" % e.message, file=sys.stderr)
    sys.exit(1)

clipboard = Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD)
clipboard.set_image(pixbuf)

with open(PIDFILE, "w") as f:
    f.write(str(os.getpid()))

GLib.MainLoop().run()

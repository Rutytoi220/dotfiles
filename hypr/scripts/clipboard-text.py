#!/usr/bin/env python3
"""Put text on the Wayland clipboard and keep it there.

The clipboard only exists as long as the process that owns it lives, so this
has to keep running for a while after the text is set.
"""
import sys
import time

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, Gtk  # noqa: E402

text = sys.argv[1] if len(sys.argv) > 1 else ""
if not text:
    sys.exit(1)

clip = Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD)
clip.set_text(text, -1)
clip.store()
print(text)

# keep owning the selection
time.sleep(120)

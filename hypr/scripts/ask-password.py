#!/usr/bin/env python3
"""Ask for a password in a small GTK dialog (no terminal needed)."""
import sys

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gtk  # noqa: E402

title = sys.argv[1] if len(sys.argv) > 1 else "Password"

dlg = Gtk.Dialog(title=title, modal=True)
dlg.add_buttons("Cancel", Gtk.ResponseType.CANCEL, "OK", Gtk.ResponseType.OK)
dlg.set_default_response(Gtk.ResponseType.OK)

entry = Gtk.Entry(visibility=False)
entry.set_placeholder_text("password")
entry.set_activates_default(True)
entry.set_width_chars(28)

box = dlg.get_content_area()
box.set_spacing(10)
box.set_border_width(14)
box.add(Gtk.Label(label="Password:"))
box.add(entry)
dlg.show_all()

resp = dlg.run()
print(entry.get_text() if resp == Gtk.ResponseType.OK else "")

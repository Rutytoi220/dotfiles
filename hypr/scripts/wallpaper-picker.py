#!/usr/bin/env python3
"""A wallpaper picker: a grid of wallpaper thumbnails, driven by the keyboard.

  h / left      previous wallpaper        j / down   row below
  l / right     next wallpaper            k / up     row above
  g / Home      first wallpaper           G / End    last wallpaper
  Enter         apply the focused wallpaper
  Escape        close

Prints the path of the selected wallpaper on stdout (and nothing else).
Thumbnails are read from the on-disk cache, so the window appears immediately;
missing ones are generated in the background.
"""
import json
import os
import subprocess
import sys
import threading

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import Gdk, GdkPixbuf, GLib, Gtk  # noqa: E402

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wallpaper_thumbnails as wt  # noqa: E402

WALLDIR = os.path.expanduser(sys.argv[1] if len(sys.argv) > 1 else "~/Pictures/Wallpapers")
COLS = 4
THUMB_W, THUMB_H = 300, 169

CSS = b"""
window { background: transparent; }

.picker {
  background-color: rgba(14, 10, 22, 0.94);
  border: 2px solid #9333ea;
  border-radius: 14px;
  padding: 16px 18px 14px 18px;
}

.header {
  padding: 0 4px 10px 4px;
  border-bottom: 1px solid rgba(147, 51, 234, 0.28);
  margin-bottom: 6px;
}

.title {
  color: #f4f4f5;
  font-family: "JetBrainsMono Nerd Font", "Noto Sans", sans-serif;
  font-size: 11pt;
  font-weight: 700;
}

.meta {
  color: #a78bfa;
  font-family: "JetBrainsMono Nerd Font", "Noto Sans", sans-serif;
  font-size: 8.5pt;
  font-weight: 600;
}

.card {
  border-radius: 10px;
  border: 2px solid transparent;
  padding: 3px;
  outline: none;
  transition: border-color 140ms ease, background-color 140ms ease;
}
.card:focus {
  outline: none;
}
.card:hover {
  border-color: rgba(192, 132, 252, 0.6);
  background-color: rgba(147, 51, 234, 0.14);
}
.card.sel {
  border-color: #c084fc;
  background-color: rgba(147, 51, 234, 0.24);
}
.card.active {
  border-color: rgba(147, 51, 234, 0.65);
}

.pic {
  border-radius: 7px;
  background-color: #1a1428;
}

.footer {
  padding: 8px 4px 0 4px;
  border-top: 1px solid rgba(147, 51, 234, 0.22);
  margin-top: 6px;
}

.selected-name {
  color: #e4e4e7;
  font-family: "JetBrainsMono Nerd Font", "Noto Sans", sans-serif;
  font-size: 9pt;
  font-weight: 600;
}

.hint {
  color: #71717a;
  font-family: "JetBrainsMono Nerd Font", "Noto Sans", sans-serif;
  font-size: 8.5pt;
}

scrollbar {
  background: transparent;
}
scrollbar slider {
  background-color: rgba(147, 51, 234, 0.45);
  border-radius: 4px;
  min-width: 5px;
}
scrollbar slider:hover {
  background-color: #c084fc;
}
"""


def get_focused_monitor_geometry():
    """Returns (width, height, is_vertical) in logical pixels for the focused monitor, or None."""
    try:
        data = json.loads(subprocess.check_output(["hyprctl", "monitors", "-j"], timeout=1))
        focused = next((m for m in data if m.get("focused")), None)
        if focused:
            w = focused.get("width", 1920)
            h = focused.get("height", 1080)
            scale = float(focused.get("scale", 1.0) or 1.0)
            if focused.get("transform", 0) in (1, 3, 5, 7):
                w, h = h, w
            log_w = int(w / scale)
            log_h = int(h / scale)
            return log_w, log_h, log_h > log_w
    except Exception:
        pass
    return None


def current_wallpaper():
    """the wallpaper that is currently applied, if we know it"""
    for p in (
        os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "hypr-wallpaper.path"),
        os.path.join(wt.cache_dir(), "current"),
    ):
        try:
            with open(p, "r", encoding="utf-8") as f:
                path = f.read().strip()
            if path and os.path.exists(path):
                return path
        except OSError:
            continue
    return None


def fade_in(widget):
    widget.set_opacity(0.0)
    state = {"i": 0}
    steps = 12

    def step():
        state["i"] += 1
        widget.set_opacity(min(1.0, state["i"] / steps))
        return state["i"] < steps

    GLib.timeout_add(10, step)


def fade_out(window, on_done):
    state = {"i": 0}
    steps = 9

    def step():
        state["i"] += 1
        window.set_opacity(max(0.0, 1.0 - state["i"] / steps))
        if state["i"] > steps:
            on_done()
            return False
        return True

    GLib.timeout_add(10, step)


def main():
    files = wt.wallpapers(WALLDIR)
    if not files:
        print(f"no wallpapers in {WALLDIR}", file=sys.stderr)
        return 1

    # the current wallpaper, so the grid can start on it
    current = current_wallpaper()

    app = Gtk.Application(application_id="dev.local.wallpaper-picker")
    state = {"cards": [], "sel": 0, "rows": 0}

    def on_activate(a):
        mon_info = get_focused_monitor_geometry()
        if mon_info and mon_info[2]:  # vertical monitor
            cols = 2
            win_w = min(680, mon_info[0] - 40)
            win_h = min(960, mon_info[1] - 80)
        else:
            cols = 4
            log_w = mon_info[0] if mon_info else 1920
            log_h = mon_info[1] if mon_info else 1080
            win_w = min(1340, log_w - 60)
            win_h = min(760, log_h - 60)

        win = Gtk.ApplicationWindow(application=a, title="Wallpaper Picker", modal=True, decorated=False, resizable=False)
        win.set_default_size(win_w, win_h)
        win.set_focusable(True)

        provider = Gtk.CssProvider()
        provider.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_display(Gdk.Display.get_default(), provider, 1000)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        root.add_css_class("picker")
        win.set_child(root)

        # Clean header bar
        header = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        header.add_css_class("header")
        title_lbl = Gtk.Label(label="󰸉  Wallpapers")
        title_lbl.add_css_class("title")
        title_lbl.set_hexpand(True)
        title_lbl.set_xalign(0.0)
        count_lbl = Gtk.Label(label=f"{len(files)} images")
        count_lbl.add_css_class("meta")
        header.append(title_lbl)
        header.append(count_lbl)
        root.append(header)

        scroller = Gtk.ScrolledWindow()
        scroller.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scroller.set_overlay_scrolling(True)
        scroller.set_vexpand(True)
        root.append(scroller)

        grid = Gtk.Grid()
        grid.set_column_spacing(12)
        grid.set_row_spacing(12)
        grid.set_halign(Gtk.Align.CENTER)
        grid.set_margin_start(2)
        grid.set_margin_end(2)
        grid.set_margin_top(4)
        grid.set_margin_bottom(4)
        scroller.set_child(grid)

        # Clean footer showing selected filename + subtle keybind hint
        footer = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        footer.add_css_class("footer")
        sel_lbl = Gtk.Label(label="")
        sel_lbl.add_css_class("selected-name")
        sel_lbl.set_hexpand(True)
        sel_lbl.set_xalign(0.0)
        hint_lbl = Gtk.Label(label="hjkl: Move   Enter: Apply   Esc: Close")
        hint_lbl.add_css_class("hint")
        footer.append(sel_lbl)
        footer.append(hint_lbl)
        root.append(footer)

        def clean_name(path):
            stem = os.path.splitext(os.path.basename(path))[0]
            if current and os.path.abspath(path) == os.path.abspath(current):
                return f"{stem}  ·  Active"
            return stem

        def pick(path):
            print(path, flush=True)
            a.quit()

        def set_sel(idx):
            cards = state["cards"]
            if not cards:
                return
            idx = max(0, min(idx, len(cards) - 1))
            cards[state["sel"]][0].remove_css_class("sel")
            state["sel"] = idx
            card, src = cards[idx]
            card.add_css_class("sel")
            sel_lbl.set_label(clean_name(src))
            card.grab_focus()   # makes the scroller follow the selection

        def move(dcol, drow):
            cards = state["cards"]
            if not cards:
                return
            row, col = divmod(state["sel"], cols)
            nrow = max(0, state["rows"] - 1)
            col = max(0, min(col + dcol, cols - 1))
            row = max(0, min(row + drow, nrow))
            set_sel(row * cols + col)

        def on_key(ctrl, keyval, keycode, state_):
            if state_ & Gdk.ModifierType.CONTROL_MASK:
                return False
            if keyval == Gdk.KEY_Escape:
                a.quit()
                return True
            if keyval in (Gdk.KEY_Return, Gdk.KEY_KP_Enter, Gdk.KEY_space):
                cards = state["cards"]
                if cards:
                    pick(cards[state["sel"]][1])
                return True
            if keyval in (Gdk.KEY_h, Gdk.KEY_Left):
                move(-1, 0)
                return True
            if keyval in (Gdk.KEY_l, Gdk.KEY_Right):
                move(1, 0)
                return True
            if keyval in (Gdk.KEY_j, Gdk.KEY_Down):
                move(0, 1)
                return True
            if keyval in (Gdk.KEY_k, Gdk.KEY_Up):
                move(0, -1)
                return True
            if keyval in (Gdk.KEY_g, Gdk.KEY_Home):
                set_sel(0)
                return True
            if keyval in (Gdk.KEY_G, Gdk.KEY_End):
                set_sel(len(state["cards"]) - 1)
                return True
            return False

        # --- build the grid from the cached thumbnails (fast) -----------------
        missing = []
        for i, src in enumerate(files):
            thumb = wt.thumb_path(src)
            if wt.is_stale(src, thumb):
                missing.append((i, src, thumb))
            card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
            card.add_css_class("card")
            if current and os.path.abspath(src) == os.path.abspath(current):
                card.add_css_class("active")
            card.set_focusable(True)

            pic = Gtk.Picture()
            pic.set_content_fit(Gtk.ContentFit.COVER)
            pic.set_size_request(THUMB_W, THUMB_H)
            pic.add_css_class("pic")
            card.append(pic)

            click = Gtk.GestureClick()
            click.connect("released", lambda *_, p=src: pick(p))
            card.add_controller(click)

            grid.attach(card, i % cols, i // cols, 1, 1)
            state["cards"].append((card, src))
            c = Gtk.EventControllerKey()
            c.connect("key-pressed", on_key)
            card.add_controller(c)

            if os.path.exists(thumb):
                if i < cols * 3:
                    pic.set_filename(thumb)
                else:
                    GLib.idle_add(lambda p=pic, t=thumb: (p.set_filename(t), False)[1])

        state["rows"] = (len(files) + cols - 1) // cols

        # --- start on the wallpaper that is currently applied ------------------
        start = 0
        if current:
            for i, (_card, src) in enumerate(state["cards"]):
                if os.path.abspath(src) == os.path.abspath(current):
                    start = i
                    break
        set_sel(start)

        # --- regenerate missing thumbnails in the background ------------------
        def worker():
            for i, src, thumb in missing:
                path = wt.ensure_thumb(src)
                if not path:
                    continue
                # schedule the repaint on the main thread
                GLib.idle_add(update_pic, i, path)

        def update_pic(i, path):
            try:
                card = state["cards"][i][0]
                pic = card.get_first_child()
                pic.set_filename(path)
            except Exception:  # noqa: BLE001
                pass
            return False

        if missing:
            threading.Thread(target=worker, daemon=True).start()

        # the window keeps its own controller as a fallback
        ctrl = Gtk.EventControllerKey()
        ctrl.connect("key-pressed", on_key)
        win.add_controller(ctrl)

        win.present()

    app.connect("activate", on_activate)
    return app.run([])


if __name__ == "__main__":
    sys.exit(main())

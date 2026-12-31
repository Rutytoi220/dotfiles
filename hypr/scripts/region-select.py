#!/usr/bin/env python3
import json
import os
import sys
import subprocess
import gi

def load_accent_rgb():
    try:
        p = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")), "hypr-wallpapers", "theme.json")
        with open(p, "r", encoding="utf-8") as f:
            rgb = json.load(f).get("accent_rgb")
            if isinstance(rgb, list) and len(rgb) == 3:
                return tuple(c / 255.0 for c in rgb)
    except Exception:
        pass
    return (0.549, 0.322, 1.0)

ACCENT_RGB = load_accent_rgb()

gi.require_version("Gtk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
from gi.repository import Gtk, GtkLayerShell, Gdk, GLib
import cairo

class RegionSelector:
    def __init__(self):
        self.display = Gdk.Display.get_default()
        self.monitors = []
        self.windows = []
        
        # Cursor & selection state in global coordinates
        self.p1 = None
        self.cur_x = 0
        self.cur_y = 0
        self.step = 8
        self.step_fast = 40
        self.mouse_pressed = False
        self.drag_start = None
        self.selected_geom = None

        # Determine initial cursor position from Hyprland
        self.init_cursor_pos()
        self.setup_windows()

    def init_cursor_pos(self):
        try:
            out = subprocess.check_output(["hyprctl", "cursorpos"], text=True, stderr=subprocess.DEVNULL).strip()
            parts = [int(p.strip()) for p in out.split(",")]
            if len(parts) == 2:
                self.cur_x, self.cur_y = parts[0], parts[1]
                return
        except Exception:
            pass
        self.cur_x, self.cur_y = 960, 540

    def setup_windows(self):
        n = self.display.get_n_monitors()
        focused_idx = 0

        # Find which monitor contains the cursor
        for i in range(n):
            mon = self.display.get_monitor(i)
            geom = mon.get_geometry()
            self.monitors.append((mon, geom))
            if (geom.x <= self.cur_x < geom.x + geom.width and
                geom.y <= self.cur_y < geom.y + geom.height):
                focused_idx = i

        for i, (mon, geom) in enumerate(self.monitors):
            win = Gtk.Window()
            win.set_app_paintable(True)
            screen = win.get_screen()
            visual = screen.get_rgba_visual()
            if visual:
                win.set_visual(visual)

            GtkLayerShell.init_for_window(win)
            GtkLayerShell.set_monitor(win, mon)
            GtkLayerShell.set_layer(win, GtkLayerShell.Layer.OVERLAY)
            GtkLayerShell.set_exclusive_zone(win, -1)
            for edge in (GtkLayerShell.Edge.TOP, GtkLayerShell.Edge.BOTTOM,
                         GtkLayerShell.Edge.LEFT, GtkLayerShell.Edge.RIGHT):
                GtkLayerShell.set_anchor(win, edge, True)

            # Give exclusive keyboard mode to the window where the cursor is
            if i == focused_idx:
                GtkLayerShell.set_keyboard_mode(win, GtkLayerShell.KeyboardMode.EXCLUSIVE)

            win.add_events(
                Gdk.EventMask.POINTER_MOTION_MASK
                | Gdk.EventMask.BUTTON_PRESS_MASK
                | Gdk.EventMask.BUTTON_RELEASE_MASK
                | Gdk.EventMask.KEY_PRESS_MASK
            )

            win.connect("draw", self.on_draw, geom)
            win.connect("key-press-event", self.on_key_press)
            win.connect("motion-notify-event", self.on_motion, geom)
            win.connect("button-press-event", self.on_button_press, geom)
            win.connect("button-release-event", self.on_button_release, geom)
            win.connect("realize", self.on_realize)

            self.windows.append(win)
            win.show_all()

    def on_realize(self, win):
        cursor = Gdk.Cursor.new_from_name(self.display, "crosshair")
        if cursor and win.get_window():
            win.get_window().set_cursor(cursor)

    def redraw_all(self):
        for w in self.windows:
            w.queue_draw()

    def on_motion(self, widget, event, geom):
        self.cur_x = int(geom.x + event.x)
        self.cur_y = int(geom.y + event.y)
        self.redraw_all()

    def on_button_press(self, widget, event, geom):
        if event.button == 1:  # Left click
            gx = int(geom.x + event.x)
            gy = int(geom.y + event.y)
            self.cur_x, self.cur_y = gx, gy
            self.mouse_pressed = True
            self.drag_start = (gx, gy)
            
            if self.p1 is None:
                self.p1 = (gx, gy)
                self.redraw_all()
            else:
                self.finish_selection(gx, gy)

    def on_button_release(self, widget, event, geom):
        if event.button == 1 and self.mouse_pressed:
            self.mouse_pressed = False
            gx = int(geom.x + event.x)
            gy = int(geom.y + event.y)
            if self.drag_start and self.p1:
                dx = abs(gx - self.drag_start[0])
                dy = abs(gy - self.drag_start[1])
                # If dragged more than 10px, treat mouse drag release as finishing selection!
                if dx > 10 or dy > 10:
                    self.finish_selection(gx, gy)

    def on_key_press(self, widget, event):
        val = event.keyval
        state = event.state
        shift = bool(state & Gdk.ModifierType.SHIFT_MASK)
        step = self.step_fast if shift else self.step

        # Escape or q: Cancel
        if val in (Gdk.KEY_Escape, Gdk.KEY_q, Gdk.KEY_Q):
            Gtk.main_quit()
            sys.exit(1)

        # HJKL & Arrow key navigation
        elif val in (Gdk.KEY_h, Gdk.KEY_H, Gdk.KEY_Left):
            self.cur_x -= step
            self.redraw_all()
        elif val in (Gdk.KEY_l, Gdk.KEY_L, Gdk.KEY_Right):
            self.cur_x += step
            self.redraw_all()
        elif val in (Gdk.KEY_k, Gdk.KEY_K, Gdk.KEY_Up):
            self.cur_y -= step
            self.redraw_all()
        elif val in (Gdk.KEY_j, Gdk.KEY_J, Gdk.KEY_Down):
            self.cur_y += step
            self.redraw_all()

        # v: set first point (visual start, nvim-style)
        elif val in (Gdk.KEY_v, Gdk.KEY_V):
            self.p1 = (self.cur_x, self.cur_y)
            self.redraw_all()

        # y: finish / yank second point (nvim-style)
        elif val in (Gdk.KEY_y, Gdk.KEY_Y):
            if self.p1 is not None:
                self.finish_selection(self.cur_x, self.cur_y)

        # m, Space, Enter: Click (1st point = start, 2nd point = end)
        elif val in (Gdk.KEY_m, Gdk.KEY_M, Gdk.KEY_space, Gdk.KEY_Return, Gdk.KEY_KP_Enter):
            if self.p1 is None:
                self.p1 = (self.cur_x, self.cur_y)
                self.redraw_all()
            else:
                self.finish_selection(self.cur_x, self.cur_y)

    def finish_selection(self, x2, y2):
        x1, y1 = self.p1
        rx = min(x1, x2)
        ry = min(y1, y2)
        rw = abs(x2 - x1)
        rh = abs(y2 - y1)
        if rw < 3 or rh < 3:
            # Accidental click at same spot; reset to point 1 at this spot
            self.p1 = (x2, y2)
            self.redraw_all()
            return
        self.selected_geom = f"{rx},{ry} {rw}x{rh}"
        Gtk.main_quit()

    def on_draw(self, widget, cr, geom):
        mx, my, mw, mh = geom.x, geom.y, geom.width, geom.height

        # Calculate selection box in global coordinates
        if self.p1 is not None:
            gx1, gy1 = self.p1
            gx2, gy2 = self.cur_x, self.cur_y
            sel_rx = min(gx1, gx2)
            sel_ry = min(gy1, gy2)
            sel_rw = abs(gx2 - gx1)
            sel_rh = abs(gy2 - gy1)
        else:
            sel_rx = sel_ry = sel_rw = sel_rh = 0

        # Draw semi-transparent dark veil over screen
        cr.set_source_rgba(0, 0, 0, 0.35)
        cr.paint()

        # Cut out and highlight the selected region
        if sel_rw > 0 and sel_rh > 0:
            loc_x = sel_rx - mx
            loc_y = sel_ry - my

            # Cut out veil so selected area is crystal clear
            cr.save()
            cr.set_operator(cairo.OPERATOR_CLEAR)
            cr.rectangle(loc_x, loc_y, sel_rw, sel_rh)
            cr.fill()
            cr.restore()

            # Dynamic accent border from active wallpaper theme
            cr.set_source_rgba(*ACCENT_RGB, 0.95)
            cr.set_line_width(2.0)
            cr.rectangle(loc_x, loc_y, sel_rw, sel_rh)
            cr.stroke()

            # Dimensions badge near current cursor if on this monitor
            cur_loc_x = self.cur_x - mx
            cur_loc_y = self.cur_y - my
            if 0 <= cur_loc_x <= mw and 0 <= cur_loc_y <= mh:
                dim_text = f"{sel_rw} × {sel_rh}"
                cr.select_font_face("JetBrainsMono Nerd Font", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD)
                cr.set_font_size(12)
                ext = cr.text_extents(dim_text)

                badge_x = cur_loc_x + 14
                badge_y = cur_loc_y + 24
                if badge_x + ext.width + 16 > mw:
                    badge_x = cur_loc_x - ext.width - 20
                if badge_y + 24 > mh:
                    badge_y = cur_loc_y - 24

                # Badge pill background
                cr.set_source_rgba(0.08, 0.08, 0.08, 0.9)
                cr.rectangle(badge_x, badge_y - 14, ext.width + 14, 20)
                cr.fill()
                cr.set_source_rgba(*ACCENT_RGB, 0.8)
                cr.rectangle(badge_x, badge_y - 14, ext.width + 14, 20)
                cr.set_line_width(1.0)
                cr.stroke()

                # Badge text
                cr.set_source_rgba(1.0, 1.0, 1.0, 1.0)
                cr.move_to(badge_x + 7, badge_y)
                cr.show_text(dim_text)

        # Crosshair at cursor position
        cur_loc_x = self.cur_x - mx
        cur_loc_y = self.cur_y - my
        if 0 <= cur_loc_x <= mw and 0 <= cur_loc_y <= mh:
            cr.set_source_rgba(*ACCENT_RGB, 0.95)  # dynamic accent
            cr.set_line_width(1.5)

            sz = 14
            cr.move_to(cur_loc_x - sz, cur_loc_y)
            cr.line_to(cur_loc_x + sz, cur_loc_y)
            cr.move_to(cur_loc_x, cur_loc_y - sz)
            cr.line_to(cur_loc_x, cur_loc_y + sz)
            cr.stroke()

            # Center point
            cr.arc(cur_loc_x, cur_loc_y, 2.5, 0, 2 * 3.14159)
            cr.fill()

        # Instruction HUD pill on monitor containing cursor
        if 0 <= cur_loc_x <= mw and 0 <= cur_loc_y <= mh:
            prompt = "HJKL: Move  |  Shift+HJKL: Fast  |  "
            prompt += "y / m / Click: Yank (End)" if self.p1 else "v / m / Click: Start"
            prompt += "  |  Esc: Cancel"
            cr.select_font_face("JetBrainsMono Nerd Font", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_NORMAL)
            cr.set_font_size(12)
            ext = cr.text_extents(prompt)
            bar_w = ext.width + 24
            bar_h = 28
            bar_x = (mw - bar_w) / 2
            bar_y = 12

            cr.set_source_rgba(0.08, 0.08, 0.08, 0.88)
            cr.rectangle(bar_x, bar_y, bar_w, bar_h)
            cr.fill()
            cr.set_source_rgba(*ACCENT_RGB, 0.4)
            cr.rectangle(bar_x, bar_y, bar_w, bar_h)
            cr.set_line_width(1.0)
            cr.stroke()

            cr.set_source_rgba(0.9, 0.9, 0.9, 1.0)
            cr.move_to(bar_x + 12, bar_y + 18)
            cr.show_text(prompt)

        return False

def main():
    selector = RegionSelector()
    Gtk.main()
    if selector.selected_geom:
        print(selector.selected_geom)
        sys.exit(0)
    else:
        sys.exit(1)

if __name__ == "__main__":
    main()

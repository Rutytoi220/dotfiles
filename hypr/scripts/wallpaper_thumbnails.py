#!/usr/bin/env python3
"""Wallpaper thumbnail cache shared by the picker and the CLI helper.

Keeping the decoded thumbnails on disk is what makes the picker fast: decoding
the 4K originals takes ~1.4s, reading the cached thumbs takes ~0.1s.
"""
import os
import re
import sys

import gi

gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf  # noqa: E402

EXTENSIONS = (".png", ".jpg", ".jpeg", ".webp", ".bmp", ".tif", ".tiff")
THUMB_W, THUMB_H = 360, 203


def cache_dir():
    base = os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache"))
    return os.path.join(base, "hypr-wallpapers")


def thumb_path(src, cache=None):
    cache = cache or cache_dir()
    name = re.sub(r"[^A-Za-z0-9._-]+", "_", os.path.basename(src))
    return os.path.join(cache, "thumbs", name + ".png")


def is_stale(src, thumb):
    try:
        return not os.path.exists(thumb) or os.path.getmtime(src) > os.path.getmtime(thumb)
    except OSError:
        return True


def ensure_thumb(src, cache=None):
    """Return the thumbnail path for src, generating it if needed. None on failure."""
    cache = cache or cache_dir()
    thumb = thumb_path(src, cache)
    if not is_stale(src, thumb):
        return thumb
    try:
        os.makedirs(os.path.dirname(thumb), exist_ok=True)
        pb = GdkPixbuf.Pixbuf.new_from_file(src)
        w, h = pb.get_width(), pb.get_height()
        if w > THUMB_W:
            h = max(1, int(h * THUMB_W / w))
            w = THUMB_W
        scaled = pb.scale_simple(w, h, GdkPixbuf.InterpType.BILINEAR)
        scaled.savev(thumb, "png", [], [])
    except Exception:  # noqa: BLE001
        return None
    return thumb


def is_image_file(path):
    if not os.path.isfile(path):
        return False
    if path.lower().endswith(EXTENSIONS):
        return True
    try:
        info, _, _ = GdkPixbuf.Pixbuf.get_file_info(path)
        return info is not None
    except Exception:
        return False


def wallpapers(walldir):
    try:
        names = os.listdir(walldir)
    except OSError:
        return []
    out = []
    for n in sorted(names, key=str.lower):
        if n.startswith("."):
            continue
        full = os.path.join(walldir, n)
        if is_image_file(full):
            out.append(full)
    return out


if __name__ == "__main__":
    walldir = os.path.expanduser(sys.argv[1] if len(sys.argv) > 1 else "~/Pictures/Wallpapers")
    cache = cache_dir()
    os.makedirs(os.path.join(cache, "thumbs"), exist_ok=True)
    rows = []
    for src in wallpapers(walldir):
        thumb = ensure_thumb(src, cache)
        if thumb:
            rows.append((thumb, src))
    with open(os.path.join(cache, "index.tsv"), "w", encoding="utf-8") as f:
        for thumb, src in rows:
            f.write(f"{thumb}\t{src}\n")
    print(f"{len(rows)} wallpapers -> {os.path.join(cache, 'index.tsv')}")

#!/usr/bin/env python3
"""Print the monitor next to the current screen in a direction.

Usage:
    monitor-neighbor.py DIRECTION X Y W H [MONITOR_ID]

DIRECTION is l/r/u/d (left/right/up/down).  h/j/k are accepted as aliases
for left/down/up.  MONITOR_ID is the `monitor` field from
`hyprctl -j activewindow`; if it is missing or stale, the monitor containing
the window centre is used.

The live output geometry is read from `hyprctl -j monitors all`.  Logical
sizes are used so rotated outputs (transform 1/3) are handled correctly.
`move-window-dir.sh` uses this when Hyprland's own directional move cannot
cross an output boundary because the two screens only partly overlap.
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path
from typing import Any

HYPRCTL = "/usr/bin/hyprctl" if Path("/usr/bin/hyprctl").exists() else "hyprctl"


def logical_rect(monitor: dict[str, Any]) -> tuple[float, float, float, float]:
    scale = float(monitor.get("scale") or 1.0)
    if scale <= 0:
        scale = 1.0
    width = float(monitor.get("width") or 0) / scale
    height = float(monitor.get("height") or 0) / scale
    if int(monitor.get("transform") or 0) % 2:
        width, height = height, width
    x = float(monitor.get("x") or 0)
    y = float(monitor.get("y") or 0)
    return x, y, x + width, y + height


def overlap(a0: float, a1: float, b0: float, b1: float) -> float:
    return max(0.0, min(a1, b1) - max(a0, b0))


def choose_target(
    monitors: list[dict[str, Any]],
    current_id: str | int | None,
    direction: str,
    window: tuple[float, float, float, float],
) -> str:
    # The caller uses Hyprland's l/r/u/d directions.  h/j/k are convenience
    # aliases for left/down/up.
    direction = {"h": "l", "j": "d", "k": "u"}.get(direction, direction)
    if direction not in {"l", "r", "u", "d"}:
        return ""

    active = [m for m in monitors if not m.get("disabled")]
    if not active:
        return ""

    wx, wy, ww, wh = window
    wc_x = wx + ww / 2.0
    wc_y = wy + wh / 2.0

    current: dict[str, Any] | None = None
    if current_id is not None:
        current = next(
            (m for m in active if str(m.get("id")) == str(current_id)),
            None,
        )
    if current is None:
        def intersection(m: dict[str, Any]) -> float:
            x0, y0, x1, y1 = logical_rect(m)
            return overlap(wx, wx + ww, x0, x1) * overlap(wy, wy + wh, y0, y1)

        candidate = max(active, key=intersection)
        if intersection(candidate) > 0:
            current = candidate
    if current is None:
        return ""

    cx0, cy0, cx1, cy1 = logical_rect(current)
    candidates: list[tuple[tuple[float, float, float, float, str], str]] = []

    for monitor in active:
        if monitor is current:
            continue
        x0, y0, x1, y1 = logical_rect(monitor)

        if direction == "r" and x0 < cx1 - 1:
            continue
        if direction == "l" and x1 > cx0 + 1:
            continue
        if direction == "d" and y0 < cy1 - 1:
            continue
        if direction == "u" and y1 > cy0 + 1:
            continue

        if direction in {"l", "r"}:
            perpendicular = overlap(cy0, cy1, y0, y1)
            contains = y0 - 1 <= wc_y <= y1 + 1
            gap = max(0.0, x0 - cx1) if direction == "r" else max(0.0, cx0 - x1)
            delta = abs((y0 + y1) / 2.0 - wc_y)
        else:
            perpendicular = overlap(cx0, cx1, x0, x1)
            contains = x0 - 1 <= wc_x <= x1 + 1
            gap = max(0.0, y0 - cy1) if direction == "d" else max(0.0, cy0 - y1)
            delta = abs((x0 + x1) / 2.0 - wc_x)

        score = (
            0.0 if contains else 1.0,
            -perpendicular,
            gap,
            delta,
            str(monitor.get("name", "")),
        )
        candidates.append((score, str(monitor.get("name", ""))))

    if not candidates:
        return ""
    candidates.sort(key=lambda item: item[0])
    return candidates[0][1]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("direction", help="h/l/j/k or l/r/u/d")
    parser.add_argument("x", type=int)
    parser.add_argument("y", type=int)
    parser.add_argument("width", type=int)
    parser.add_argument("height", type=int)
    parser.add_argument("monitor_id", nargs="?", default=None)
    args = parser.parse_args(argv)

    proc = subprocess.run(
        [HYPRCTL, "-j", "monitors", "all"],
        capture_output=True,
        text=True,
        timeout=10,
    )
    if proc.returncode != 0:
        return 1
    try:
        monitors = json.loads(proc.stdout)
    except json.JSONDecodeError:
        return 1

    target = choose_target(
        monitors,
        args.monitor_id,
        args.direction,
        (args.x, args.y, args.width, args.height),
    )
    if target:
        print(target)
    return 0


if __name__ == "__main__":
    sys.exit(main())

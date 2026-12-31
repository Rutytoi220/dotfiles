#!/usr/bin/env python3
"""Apply the conditional Hyprland monitor layout.

Layout rules
------------
* eDP-1 by itself:
    eDP-1 horizontal at 0,0.
* eDP-1 + DP-1, no HDMI-A-1:
    eDP-1 horizontal on the left; DP-1 rotated vertical on the right.
* HDMI-A-1 connected:
    HDMI-A-1 horizontal top-left, DP-1 horizontal directly below it,
    eDP-1 horizontal and vertically centred on the right.

The static `monitorv2` rules in hyprland.conf are only a fallback.  In
Hyprland 0.56, changing a `monitorv2[...]` keyword through hyprctl updates the
config value but does not move an output that is already connected.  The
legacy `monitor` keyword does move it live, so that is what this script uses.

Modes and scale are preserved from the currently active monitor settings.
"""

from __future__ import annotations

import argparse
import fcntl
import json
import logging
import os
import socket
import subprocess
import sys
import threading
import time
from logging.handlers import RotatingFileHandler
from pathlib import Path
from typing import Any

HYPRCTL = "/usr/bin/hyprctl" if Path("/usr/bin/hyprctl").exists() else "hyprctl"
LOG = logging.getLogger("monitor-layout")
EVENT_SOCKET = ".socket2.sock"
LAYOUT_EVENTS = {
    "monitoradded",
    "monitoraddedv2",
    "monitorremoved",
    "monitorremovedv2",
    "configreloaded",
}


def runtime_dir() -> Path:
    base = os.environ.get("XDG_RUNTIME_DIR")
    if not base:
        base = f"/run/user/{os.getuid()}"
    return Path(base)


def stream_flag_path() -> Path:
    return runtime_dir() / "sunshine-stream.flag"


def instance_signature() -> str:
    signature = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")
    hypr_dir = runtime_dir() / "hypr"
    if signature and (hypr_dir / signature).is_dir():
        return signature
    if hypr_dir.is_dir():
        candidates = sorted(
            (p for p in hypr_dir.iterdir() if p.is_dir()),
            key=lambda p: p.stat().st_mtime,
            reverse=True,
        )
        if candidates:
            os.environ["HYPRLAND_INSTANCE_SIGNATURE"] = candidates[0].name
            return candidates[0].name
    if not signature:
        raise RuntimeError("HYPRLAND_INSTANCE_SIGNATURE is not set")
    return signature


def event_socket_path() -> Path:
    return runtime_dir() / "hypr" / instance_signature() / EVENT_SOCKET


def hyprctl_json(args: list[str]) -> Any:
    proc = subprocess.run(
        [HYPRCTL, "-j", *args],
        capture_output=True,
        text=True,
        timeout=10,
    )
    if proc.returncode != 0:
        message = proc.stderr.strip() or proc.stdout.strip() or "unknown error"
        raise RuntimeError(f"{HYPRCTL} {' '.join(args)} failed: {message}")
    return json.loads(proc.stdout)


def active_monitors() -> dict[str, dict[str, Any]]:
    monitors: dict[str, dict[str, Any]] = {}
    for monitor in hyprctl_json(["monitors", "all"]):
        if monitor.get("disabled"):
            continue
        name = monitor.get("name")
        if name:
            monitors[name] = monitor
    return monitors


def logical_size(monitor: dict[str, Any]) -> tuple[float, float]:
    scale = float(monitor.get("scale") or 1.0)
    if scale <= 0:
        scale = 1.0
    return (
        float(monitor.get("width") or 0) / scale,
        float(monitor.get("height") or 0) / scale,
    )


def mode_string(monitor: dict[str, Any]) -> str:
    width = int(monitor.get("width") or 0)
    height = int(monitor.get("height") or 0)
    refresh = float(monitor.get("refreshRate") or 0)
    if width <= 0 or height <= 0 or refresh <= 0:
        return "preferred"
    return f"{width}x{height}@{refresh:g}"


def classify_monitors(
    monitors: dict[str, dict[str, Any]],
) -> tuple[str | None, str | None, str | None]:
    """Identify (main_name, dp_name, edp_name) by model/description, not DP index."""
    edp_name = "eDP-1" if "eDP-1" in monitors else None
    main_name: str | None = None
    dp_name: str | None = None
    for name, mon in monitors.items():
        if name == edp_name:
            continue
        blob = " ".join(
            str(mon.get(k) or "") for k in ("description", "make", "model")
        ).lower()
        if "xiaomi" in blob or "mi monitor" in blob:
            main_name = name
        elif "arzopa" in blob:
            dp_name = name
    if main_name is None:
        for fallback in ("HDMI-A-1", "DP-5", "DP-7"):
            if fallback in monitors and fallback != dp_name:
                main_name = fallback
                break
    if dp_name is None:
        for fallback in ("DP-1", "DP-2", "DP-3"):
            if fallback in monitors and fallback != main_name:
                dp_name = fallback
                break
    return main_name, dp_name, edp_name


def best_mode_for(name: str, mon: dict[str, Any], role: str) -> str:
    """Pick the highest native mode for the Xiaomi main monitor, else keep active."""
    if role == "main":
        modes = mon.get("availableModes") or []
        best_hz = 0.0
        best_str = ""
        for m in modes:
            if not isinstance(m, str) or not m.startswith("2560x1440@"):
                continue
            try:
                hz = float(m.split("@", 1)[1].rstrip("Hz"))
            except ValueError:
                continue
            if hz > best_hz:
                best_hz = hz
                best_str = f"2560x1440@{hz:g}"
        if best_str:
            return best_str
    return mode_string(mon)


def compute_layout(
    monitors: dict[str, dict[str, Any]],
) -> dict[str, dict[str, float | int | str]]:
    """Return desired x/y/transform/scale/mode for each known active output."""
    main_name, dp_name, edp_name = classify_monitors(monitors)
    has_edp = edp_name is not None
    has_hdmi = main_name is not None
    has_dp = dp_name is not None
    layout: dict[str, dict[str, float | int | str]] = {}

    def add(name: str, x: float, y: float, transform: int, role: str = "") -> None:
        layout[name] = {
            "x": int(round(x)),
            "y": int(round(y)),
            "transform": int(transform),
            "scale": float(monitors[name].get("scale") or 1.0),
            "mode": best_mode_for(name, monitors[name], role),
        }

    # While Sunshine is streaming in portal mode, PipeWire streams lack monitor
    # offset metadata so Sunshine assumes (0, 0). Pin eDP-1 to (0, 0) for the
    # duration of the stream so absolute mouse coordinates land on eDP-1.
    if has_edp and stream_flag_path().exists():
        edp_w, _ = logical_size(monitors["eDP-1"])
        add("eDP-1", 0, 0, 0)
        if has_hdmi and has_dp:
            _, hdmi_h = logical_size(monitors[main_name])
            add(main_name, edp_w, 0, 0)
            add(dp_name, edp_w, hdmi_h, 0)
        elif has_hdmi:
            add(main_name, edp_w, 0, 0)
        elif has_dp:
            add(dp_name, edp_w, 0, 1)
        return layout

    if has_hdmi and has_dp:
        # Main monitor (Xiaomi) on top, portable (ARZOPA) below it and
        # right-aligned to meet eDP-1 cleanly with no horizontal gap.
        # eDP-1 (if present) is horizontal on the right, vertically centred
        # against the combined height.
        main_mode = best_mode_for(main_name, monitors[main_name], "main")
        if main_mode.startswith("2560x1440"):
            hdmi_w, hdmi_h = 2560.0, 1440.0
        else:
            hdmi_w, hdmi_h = logical_size(monitors[main_name])
        dp_w, dp_h = logical_size(monitors[dp_name])
        add(main_name, 0, 0, 0, role="main")
        add(dp_name, max(hdmi_w, dp_w) - dp_w, hdmi_h, 0, role="dp")
        if has_edp:
            edp_w, edp_h = logical_size(monitors[edp_name])
            add(
                edp_name,
                max(hdmi_w, dp_w),
                (hdmi_h + dp_h - edp_h) / 2.0,
                0,
                role="edp",
            )
    elif has_dp and has_edp:
        # Only the portable monitor and the laptop panel: eDP horizontal on
        # the left, DP rotated 90 degrees on the right.
        edp_w, _ = logical_size(monitors["eDP-1"])
        add("eDP-1", 0, 0, 0)
        add(dp_name, edp_w, 0, 1)
    elif has_hdmi and has_edp:
        # Main and the laptop panel, no portable: both horizontal, eDP to the
        # right and vertically centred against the main monitor.
        hdmi_w, hdmi_h = logical_size(monitors[main_name])
        _, edp_h = logical_size(monitors["eDP-1"])
        add(main_name, 0, 0, 0)
        add("eDP-1", hdmi_w, (hdmi_h - edp_h) / 2.0, 0)
    elif has_dp:
        # Laptop panel disabled/closed, only the portable monitor: keep it
        # vertical.  There is no second screen to place it beside.
        add(dp_name, 0, 0, 1)
    elif has_hdmi:
        add(main_name, 0, 0, 0)
    elif has_edp:
        add("eDP-1", 0, 0, 0)

    return layout


def describe_layout(layout: dict[str, dict[str, float | int]]) -> str:
    lines = []
    for name in sorted(layout):
        item = layout[name]
        lines.append(
            f"{name}: {item['x']}x{item['y']} "
            f"transform={item['transform']} scale={item['scale']:g}"
        )
    return "\n".join(lines) if lines else "(no known active outputs)"


def apply_layout(dry_run: bool = False) -> int:
    try:
        monitors = active_monitors()
    except Exception:
        LOG.exception("could not read Hyprland monitors")
        return 1

    layout = compute_layout(monitors)
    if not layout:
        LOG.warning("no known active outputs; leaving the layout alone")
        return 0

    if dry_run:
        print("Desired layout:")
        print(describe_layout(layout))
        print()

    failures = 0
    batch_cmds: list[str] = []
    batch_rules: list[str] = []
    for name in layout:
        desired = layout[name]
        monitor = monitors[name]
        current = (
            int(monitor.get("x") or 0),
            int(monitor.get("y") or 0),
            int(monitor.get("transform") or 0),
        )
        wanted = (
            int(desired["x"]),
            int(desired["y"]),
            int(desired["transform"]),
        )
        current_scale = float(monitor.get("scale") or 1.0)
        desired_scale = float(desired["scale"])
        cur_mode = mode_string(monitor)
        desired_mode = str(desired.get("mode") or cur_mode)
        mode_same = cur_mode == desired_mode or (
            "@" in cur_mode
            and "@" in desired_mode
            and cur_mode.split("@")[0] == desired_mode.split("@")[0]
            and abs(float(cur_mode.split("@")[1]) - float(desired_mode.split("@")[1])) < 0.5
        )
        unchanged = current == wanted and abs(current_scale - desired_scale) < 1e-6 and mode_same

        if dry_run:
            state = "unchanged" if unchanged else "would apply"
            print(
                f"{name}: {state}: {desired_mode}, "
                f"{desired['x']}x{desired['y']}, "
                f"scale={desired_scale:g}, transform={desired['transform']}"
            )
            continue

        if unchanged:
            LOG.debug("%s is already in the desired position", name)
            continue

        rule = (
            f"{name},{desired_mode},"
            f"{desired['x']}x{desired['y']},{desired_scale:g},"
            f"transform,{desired['transform']}"
        )
        pos_str = f"{desired['x']}x{desired['y']}"
        lua_code = (
            f"hl.monitor({{ output = {json.dumps(name)}, "
            f"mode = {json.dumps(desired_mode)}, "
            f"position = {json.dumps(pos_str)}, "
            f"scale = {desired_scale:g}, "
            f"transform = {desired['transform']} }})"
        )
        batch_cmds.append(f"eval {lua_code}")
        batch_rules.append(rule)

    if batch_cmds:
        try:
            proc = subprocess.run(
                [HYPRCTL, "--batch", "; ".join(batch_cmds)],
                capture_output=True,
                text=True,
                timeout=10,
            )
            if proc.returncode != 0 or "error" in proc.stdout.lower():
                LOG.error(
                    "batch monitor update failed: stdout=%r stderr=%r",
                    proc.stdout.strip(),
                    proc.stderr.strip(),
                )
                failures += 1
            else:
                for rule in batch_rules:
                    LOG.info("applied monitor rule (batch): %s", rule)
        except Exception:
            LOG.exception("could not apply batch monitor rules")
            failures += 1

    if dry_run:
        print()
    if not dry_run:
        sync_workspaces_and_primary(monitors)

    return 1 if failures else 0


def sync_workspaces_and_primary(monitors: dict[str, dict[str, Any]]) -> None:
    """Keep XWayland primary on the main monitor and pin ws 1-5/6-10/11-15."""
    main_name, dp_name, edp_name = classify_monitors(monitors)
    if main_name:
        try:
            subprocess.run(
                ["xrandr", "--output", main_name, "--primary"],
                capture_output=True,
                timeout=5,
            )
        except Exception:
            pass
    try:
        ws_list = hyprctl_json(["workspaces"])
    except Exception:
        return
    ws_owner = {int(w["id"]): str(w.get("monitor") or "") for w in ws_list if "id" in w}
    targets: list[tuple[int, str]] = []
    if main_name:
        targets += [(ws, main_name) for ws in range(1, 6)]
    if edp_name:
        targets += [(ws, edp_name) for ws in range(6, 11)]
    if dp_name:
        targets += [(ws, dp_name) for ws in range(11, 16)]
    cmds = [
        f"eval hl.dispatch(hl.dsp.workspace.move({{ workspace = {ws}, monitor = {json.dumps(mon)} }}))"
        for ws, mon in targets
        if ws_owner.get(ws) != mon
    ]
    if cmds:
        try:
            subprocess.run(
                [HYPRCTL, "--batch", "; ".join(cmds)],
                capture_output=True,
                timeout=10,
            )
        except Exception:
            pass


def connect_event_socket() -> socket.socket:
    path = event_socket_path()
    last_error: Exception | None = None
    for _ in range(20):
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        try:
            sock.connect(str(path))
            return sock
        except OSError as exc:
            last_error = exc
            sock.close()
            time.sleep(0.5)
    raise RuntimeError(f"could not connect to {path}: {last_error}")


def watch() -> int:
    signature = instance_signature()
    lock_path = runtime_dir() / "hypr" / signature / "monitor-layout.lock"
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    lock_file = lock_path.open("w")
    try:
        fcntl.flock(lock_file.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        LOG.info("another monitor-layout watcher is already running; exiting")
        lock_file.close()
        return 0

    try:
        LOG.info("monitor-layout watcher starting")
        apply_layout()
        t = threading.Thread(target=watch_sunshine_log, daemon=True)
        t.start()
        sock = connect_event_socket()
        with sock:
            stream = sock.makefile("r", encoding="utf-8", errors="replace")
            try:
                for line in stream:
                    event = line.split(">>", 1)[0].strip()
                    if event not in LAYOUT_EVENTS:
                        continue
                    LOG.info("layout event: %s", line.strip())
                    # Give the compositor time to finish adding/removing the
                    # output, then apply once more after the initial settle.
                    time.sleep(0.35)
                    apply_layout()
                    time.sleep(0.65)
                    apply_layout()
            finally:
                stream.close()
    except Exception:
        LOG.exception("monitor-layout watcher stopped")
        return 1
    finally:
        try:
            fcntl.flock(lock_file.fileno(), fcntl.LOCK_UN)
        except Exception:
            pass
        lock_file.close()

    LOG.info("monitor-layout watcher stopped because the event socket closed")
    return 0


def setup_logging(verbose: bool, console: bool) -> None:
    log_dir = Path.home() / ".local/state/hypr"
    log_dir.mkdir(parents=True, exist_ok=True)
    handlers: list[logging.Handler] = [
        RotatingFileHandler(
            log_dir / "monitor-layout.log",
            maxBytes=200_000,
            backupCount=2,
            encoding="utf-8",
        )
    ]
    if console or verbose:
        handlers.append(logging.StreamHandler())
    logging.basicConfig(
        level=logging.DEBUG if verbose else logging.INFO,
        format="%(asctime)s %(levelname)s %(message)s",
        handlers=handlers,
        force=True,
    )


def set_stream_mode(enabled: bool) -> int:
    lock_path = runtime_dir() / "sunshine-stream-mode.lock"
    lock_file = lock_path.open("w")
    try:
        fcntl.flock(lock_file.fileno(), fcntl.LOCK_EX)
        if enabled:
            stream_flag_path().write_text("1\n", encoding="utf-8")
        else:
            stream_flag_path().unlink(missing_ok=True)
        return apply_layout(dry_run=False)
    finally:
        try:
            fcntl.flock(lock_file.fileno(), fcntl.LOCK_UN)
        except Exception:
            pass
        lock_file.close()


def watch_sunshine_log() -> None:
    """Sync monitor layout & Right Alt mapping on Moonlight connect/disconnect."""
    log_path = Path.home() / ".config/sunshine/sunshine.log"
    pos = 0
    inode = None
    if log_path.exists():
        st = log_path.stat()
        inode = st.st_ino
        pos = st.st_size
    while True:
        try:
            if not log_path.exists():
                time.sleep(1.0)
                continue
            st = log_path.stat()
            if st.st_ino != inode or st.st_size < pos:
                inode = st.st_ino
                pos = 0
            if st.st_size > pos:
                with log_path.open("r", encoding="utf-8", errors="replace") as f:
                    f.seek(pos)
                    chunk = f.read()
                    pos = f.tell()
                for line in chunk.splitlines():
                    if ("New streaming session started" in line or "CLIENT CONNECTED" in line) and not stream_flag_path().exists():
                        LOG.info("sunshine connect detected in log")
                        set_stream_mode(True)
                    elif "CLIENT DISCONNECTED" in line and stream_flag_path().exists():
                        LOG.info("sunshine disconnect detected in log")
                        set_stream_mode(False)
        except Exception:
            LOG.exception("error tailing sunshine log")
        time.sleep(0.4)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--watch",
        action="store_true",
        help="apply once, then re-apply when monitors are added or removed",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="print the desired layout without changing monitors",
    )
    parser.add_argument(
        "--stream-start",
        action="store_true",
        help="move eDP-1 to 0x0 while Sunshine is streaming",
    )
    parser.add_argument(
        "--stream-stop",
        action="store_true",
        help="restore normal monitor layout after Sunshine stops",
    )
    parser.add_argument("--verbose", action="store_true", help="debug logging")
    args = parser.parse_args(argv)

    if args.watch and (args.dry_run or args.stream_start or args.stream_stop):
        parser.error("--watch cannot be combined with other mode flags")

    setup_logging(args.verbose, console=not args.watch)
    if args.watch:
        return watch()
    instance_signature()
    if args.stream_start:
        return set_stream_mode(True)
    if args.stream_stop:
        return set_stream_mode(False)
    return apply_layout(dry_run=args.dry_run)


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Fix the audio output.

What this does:

1. Picks the speakers you actually listen on and makes sure they are
   unmuted and at a sane volume.
2. Points the echo-cancel module at those speakers, so the module knows
   what is being played and can cancel it out of the microphone.
3. Makes the applications play into the echo-cancel sink and record from
   the echo-cancel source - that is the only way the acoustic echo
   cancellation gets a reference to work with.

Why the module has to be pinned to a real device: PipeWire 1.6 removed the
old "source ="/"sink =" arguments of module-echo-cancel, so the module
follows the default devices.  The default source is the module's own
output, so it ended up capturing from itself, PipeWire noticed the loop
and tore the graph down - which is why selecting the echo-cancel source
and sink killed all sound.  Pinning both ends with target.object keeps the
graph acyclic no matter what the defaults are.

The pipewire configuration is written from here, so the pin always matches
the speakers that were picked.
"""
import fcntl
import os
import re
import select
import subprocess
import sys
import time

PIPEWIRE_CONF = os.path.expanduser(
    "~/.config/pipewire/pipewire.conf.d/50-echo-cancel.conf")

TEMPLATE = """# Echo cancellation for the microphone.
#
# Written by ~/.config/hypr/scripts/audio-fix.py - the device below is the
# microphone that was plugged in when the session started.
#
# The K38 is a condenser mic, so it picks up whatever the speakers are
# playing and feeds it back into the room.  The echo-cancel module runs the
# WebRTC AEC (acoustic echo cancellation) on the source, using the speaker
# output as the reference - so the speaker output is cancelled out of the
# microphone signal.
#
# "monitor.mode = true" is what makes this work without a virtual sink: the
# module takes its reference from the monitor ports of the *default* sink, so
# the applications play straight to the speakers and the module still knows
# what is being played.  The sound menu keeps showing the real device, and
# switching to another speaker (or unplugging the headset) keeps working -
# the module follows.
#
# The microphone still has to be named explicitly.  PipeWire 1.6 removed the
# old "source ="/"sink =" arguments of this module, so it follows the default
# source - and the default source is the module's own output, so it captured
# from itself, PipeWire noticed the loop and tore the graph down.  That is
# why selecting the echo-cancel source and sink killed all sound.
# "target.object" pins the capture to the real microphone and keeps the graph
# acyclic.
#
context.modules = [
    {{
        name = libpipewire-module-echo-cancel
        args = {{
            library.name = "aec/libspa-aec-webrtc"
            monitor.mode = true
            capture.props = {{
                target.object = "{source}"
                node.description = "{source_label} (raw)"
            }}
            source.props = {{
                node.description = "{source_label} (echo cancelled)"
            }}
        }}
        flags = [ "node.name=echo-cancel" ]
    }}
]
"""


def run(cmd):
    return subprocess.run(cmd, capture_output=True, text=True)


def sinks():
    """[(name, rate, muted, volume, port, description)] from pactl"""
    out = run(["pactl", "list", "sinks"]).stdout
    result, cur = [], {}
    for line in out.splitlines():
        line = line.strip()
        m = re.match(r"Name: (\S+)", line)
        if m:
            if cur.get("name"):
                result.append(cur)
            cur = {"name": m.group(1)}
            continue
        m = re.match(r"Description: (.*)", line)
        if m and cur.get("name"):
            cur["desc"] = m.group(1).strip()
            continue
        m = re.match(r"Sample Specification: .*? (\d+)Hz", line)
        if m:
            cur["rate"] = int(m.group(1))
            continue
        m = re.match(r"Mute: (\w+)", line)
        if m:
            cur["muted"] = m.group(1) == "yes"
            continue
        m = re.match(r"Volume: front-left: (\d+)", line)
        if m:
            cur["vol"] = int(m.group(1)) // 655
            continue
        m = re.match(r"Active Port: (.*)", line)
        if m and cur.get("name"):
            cur["port"] = m.group(1)
    if cur.get("name"):
        result.append(cur)
    return result


def sources():
    """[(name, description)] of the capture sources"""
    out = run(["pactl", "list", "sources"]).stdout
    result, cur = [], {}
    for line in out.splitlines():
        line = line.strip()
        m = re.match(r"Name: (.*)", line)
        if m:
            if cur.get("name"):
                result.append(cur)
            cur = {"name": m.group(1).strip()}
            continue
        m = re.match(r"Description: (.*)", line)
        if m and cur.get("name"):
            cur["desc"] = m.group(1).strip()
    if cur.get("name"):
        result.append(cur)
    return result


def pick_sink(sl):
    """The speakers.

    A connected USB headset (EPOS H3PRO) comes first. Then the laptop headphone
    jack, then other USB / monitor outputs.
    """
    def rate48(s):
        return s.get("rate") == 48000

    def usable(s):
        n = s.get("name", "")
        return rate48(s) and "echo-cancel" not in n and "Speaker" not in n

    for s in sl:
        if usable(s) and re.search(r"EPOS|H3PRO", s.get("name", ""), re.I):
            return s
    for s in sl:
        if usable(s) and "usb-" in s.get("name", ""):
            return s
    for s in sl:
        if usable(s) and re.search(r"Headphones", s.get("name", ""), re.I):
            return s
    for s in sl:
        if usable(s):
            return s
    return sl[0] if sl else None


def pick_source(srcs):
    """The microphone: the K38, then EPOS headset mic, otherwise the built-in one."""
    for s in srcs:
        n = s.get("name", "")
        d = s.get("desc", "")
        if ("K38" in n or "K38" in d) and "mono" not in n and "mono" not in d:
            continue
        if "K38" in n or "K38" in d:
            return s
    for s in srcs:
        n = s.get("name", "")
        if re.search(r"EPOS|H3PRO", n, re.I) and ".monitor" not in n:
            return s
    for s in srcs:
        n = s.get("name", "")
        if "alsa_input.pci-" in n and ".monitor" not in n and "Mic" in n:
            return s
    for s in srcs:
        n = s.get("name", "")
        if ".monitor" not in n and "alsa_input" in n:
            return s
    return None


def label(entry, fallback):
    """A short human name for a device"""
    return entry.get("desc") or fallback


def write_pipewire_conf(sink_name, sink_label, source_name, source_label):
    """Write the echo-cancel configuration, and report whether it changed."""
    text = TEMPLATE.format(sink=sink_name, sink_label=sink_label,
                           source=source_name, source_label=source_label)
    try:
        with open(PIPEWIRE_CONF) as f:
            old = f.read()
    except OSError:
        old = None
    if old == text:
        return False
    os.makedirs(os.path.dirname(PIPEWIRE_CONF), exist_ok=True)
    with open(PIPEWIRE_CONF, "w") as f:
        f.write(text)
    return True


def current_default_sink():
    res = run(["pactl", "get-default-sink"])
    return res.stdout.strip() if res.returncode == 0 else ""


def current_default_source():
    res = run(["pactl", "get-default-source"])
    return res.stdout.strip() if res.returncode == 0 else ""


def is_usable_existing_sink(name, sl):
    """True if `name` is an existing real output sink the user intentionally picked."""
    if not name or "echo-cancel" in name or "auto_null" in name:
        return False
    return any(s.get("name") == name for s in sl)


def apply_audio(wait_usb=False, allow_restart=False):
    if wait_usb:
        for _ in range(6):
            srcs = sources()
            sl = sinks()
            if any("K38" in s.get("name", "") or "K38" in s.get("desc", "") for s in srcs) and any("usb-" in s.get("name", "") for s in sl):
                break
            time.sleep(0.5)

    sl = sinks()
    srcs = sources()
    if not sl:
        print("audio-fix: no sinks found", file=sys.stderr)
        return 0

    existing_sink = current_default_sink()
    if is_usable_existing_sink(existing_sink, sl):
        s = next(item for item in sl if item.get("name") == existing_sink)
        preserve_sink = True
    else:
        s = pick_sink(sl)
        preserve_sink = False
    if not s:
        return 0
    sink_name = s["name"]
    sink_label = label(s, sink_name)
    print("audio-fix: speakers -> %s (%sHz)" % (sink_name, s.get("rate")),
          file=sys.stderr)

    src = pick_source(srcs)
    if not src:
        print("audio-fix: no microphone found", file=sys.stderr)
        return 0
    source_name = src["name"]
    source_label = label(src, source_name)
    print("audio-fix: microphone -> %s" % source_name, file=sys.stderr)

    # --- the echo-cancel module points at the chosen microphone -----------
    changed = write_pipewire_conf(sink_name, sink_label, source_name,
                                   source_label)
    # Never restart the live PipeWire stack on speaker/mic hotplug: restarting
    # kills every running client's connection (Vesktop "No input devices",
    # Undertale/OpenAL permanent silence). The updated config will take effect
    # cleanly on next login or when explicitly run with --restart-pipewire.
    if changed and allow_restart:
        print("audio-fix: the echo-cancel configuration changed, "
              "restarting pipewire stack", file=sys.stderr)
        run(["systemctl", "--user", "restart", "pipewire", "wireplumber", "pipewire-pulse", "xdg-desktop-portal-hyprland"])
        for _ in range(50):
            time.sleep(0.1)
            if run(["pactl", "info"]).returncode == 0:
                break
        time.sleep(1)
        # Re-read devices after PipeWire/WirePlumber restart; WirePlumber
        # restores default-nodes from state so check existing default again.
        sl = sinks()
        srcs = sources()
        existing_sink = current_default_sink()
        if is_usable_existing_sink(existing_sink, sl):
            s = next(item for item in sl if item.get("name") == existing_sink)
            preserve_sink = True
        else:
            s = pick_sink(sl) or s
            preserve_sink = False
        sink_name = s["name"]
        sink_label = label(s, sink_name)
    elif changed:
        print("audio-fix: updated echo-cancel config (skipping PipeWire restart "
              "to keep running apps alive)", file=sys.stderr)

    # Only override the default sink if there wasn't already a valid real sink
    # selected (e.g. broken echo-cancel-sink/auto_null or unplugged device).
    if not preserve_sink:
        run(["pactl", "set-sink-mute", sink_name, "0"])
        run(["pactl", "set-default-sink", sink_name])
        print("audio-fix: playing through %s" % sink_label, file=sys.stderr)

    out = ""
    for _ in range(20):
        out = run(["wpctl", "status"]).stdout
        if "echo-cancel-source" in out:
            break
        time.sleep(0.1)

    cur_src = current_default_source()
    if "echo-cancel-source" in out:
        if cur_src != "echo-cancel-source":
            # WirePlumber restores the mute state by node name, so a source that
            # was muted once stays muted across module restarts.
            run(["pactl", "set-source-mute", "echo-cancel-source", "0"])
            run(["pactl", "set-default-source", "echo-cancel-source"])
            print("audio-fix: recording from the echo-cancelled signal",
                  file=sys.stderr)
    elif cur_src != source_name:
        run(["pactl", "set-default-source", source_name])

    return 0


# Match device/card add/remove events strictly ("... #123"), NOT stream
# events like "'new' on sink-input #..." or "'remove' on source-output #...".
HW_EVENT_RE = re.compile(r"Event '(?:new|remove)' on (?:sink|source|card) #")


def watch():
    lock_path = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "audio-fix.lock")
    try:
        lock_file = open(lock_path, "w")
        fcntl.flock(lock_file.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
    except (BlockingIOError, OSError):
        print("audio-fix: another watcher is already running", file=sys.stderr)
        return 0

    apply_audio(wait_usb=True, allow_restart=False)

    proc = subprocess.Popen(["pactl", "subscribe"], stdout=subprocess.PIPE, text=True)
    try:
        while True:
            line = proc.stdout.readline()
            if not line:
                break
            if HW_EVENT_RE.search(line):
                time.sleep(1.2)
                # Drain any events buffered during debounce.  The subscription
                # itself dies when the pipewire stack is restarted, and an
                # endless select/readline loop on the EOF burns CPU and stops
                # the watcher from ever seeing devices again.
                while select.select([proc.stdout], [], [], 0.0)[0]:
                    if not proc.stdout.readline():
                        break
                if proc.poll() is not None:
                    break
                try:
                    apply_audio(wait_usb=False, allow_restart=False)
                except Exception as e:
                    print("audio-fix error:", e, file=sys.stderr)
    except KeyboardInterrupt:
        pass
    finally:
        proc.terminate()
    return 0


def main():
    if "--watch" in sys.argv:
        return watch()
    return apply_audio(wait_usb=False, allow_restart=("--restart-pipewire" in sys.argv))


if __name__ == "__main__":
    sys.exit(main())

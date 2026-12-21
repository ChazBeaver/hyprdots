#!/usr/bin/python3 -I
"""Hold playing MPRIS sessions until Voxtype and the original output are ready."""
import fcntl
import json
import os
from pathlib import Path
import subprocess
import time

from gi.repository import Gio, GLib

RUNTIME = Path(os.environ["XDG_RUNTIME_DIR"]) / "voxtype"
PLAYER = "org.mpris.MediaPlayer2.Player"
PATH = "/org/mpris/MediaPlayer2"
DBUS = "org.freedesktop.DBus"


def call(bus, dest, interface, method, *args):
    try:
        params = GLib.Variant("(" + "s" * len(args) + ")", args) if args else None
        result = bus.call_sync(dest, "/org/freedesktop/DBus" if dest == DBUS else PATH,
                               interface, method, params, None,
                               Gio.DBusCallFlags.NO_AUTO_START, 350, None)
        return result.unpack()
    except GLib.Error:
        return None


def status(bus, owner):
    result = call(bus, owner, DBUS + ".Properties", "Get", PLAYER, "PlaybackStatus")
    return result[0] if result else None


def players(bus):
    names = call(bus, DBUS, DBUS, "ListNames")
    for name in names[0] if names else []:
        if name.startswith("org.mpris.MediaPlayer2.") and name != "org.mpris.MediaPlayer2.playerctld":
            owner = call(bus, DBUS, DBUS, "GetNameOwner", name)
            if owner:
                yield owner[0]  # Never address a replacement process by its public name.


def route():
    def pulse(*args):
        return subprocess.check_output(["/usr/bin/pactl", *args], timeout=0.5, text=True).strip()
    try:
        default = pulse("get-default-sink")
        for sink in json.loads(pulse("-f", "json", "list", "sinks")):
            if sink["name"] != default:
                continue
            props = sink["properties"]
            if default.startswith("bluez_output."):
                return props["api.bluez5.address"], props["api.bluez5.profile"]
            return default, "local"
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        pass  # A profile switch briefly removes the sink.
    return None


def state():
    with (RUNTIME / "state").open() as stream:
        return stream.read().strip(), os.fstat(stream.fileno()).st_mtime_ns


def wait_ready(original, bus, paused):
    # A second dictation inherits the pause, even during the stereo transition.
    deadline = time.monotonic() + 100
    check = time.monotonic() + 0.6
    idle = settled = None
    stamp = None
    while time.monotonic() < deadline:
        time.sleep(0.15)
        phase, changed = state()
        now = time.monotonic()
        if now >= check:
            # Give up ownership when a player closes, stops or resumes independently.
            for owner in list(paused):
                if status(bus, owner) != "Paused":
                    paused.remove(owner)
            if not paused:
                return None
            check = now + 0.5
        if changed != stamp and phase == "recording":
            deadline = now + 100  # 60-second cap plus time for transcription
        if changed != stamp or phase != "idle":
            idle = settled = None
            stamp = changed
        if phase in ("", "recording", "transcribing"):
            continue
        if phase != "idle":
            return None
        if idle is None:
            idle = now
        if now - idle > 8:
            return None
        current = route()
        if current is None or current[0] != original[0]:
            settled = None
            continue
        # A fixed headset test may intentionally stay in headset mode.
        if current[1] != "local" and not current[1].startswith("a2dp"):
            if original[1].startswith("a2dp") or current != original or now - idle < 2.2:
                settled = None
                continue
        if settled is None or settled[0] != current:
            settled = current, now
        if now - settled[1] >= 0.45 and state() == ("idle", stamp):
            return stamp
    return None


def main():
    with (RUNTIME / "hold-media.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        if state()[0] != "recording":
            return
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        original = route()
        if not original:
            return
        paused = set()
        for owner in set(players(bus)):
            if status(bus, owner) == "Playing" and state()[0] == "recording":
                if call(bus, owner, PLAYER, "Pause") is not None:
                    paused.add(owner)
        if not paused:
            return
        stamp = wait_ready(original, bus, paused)
        if stamp is not None:
            for owner in paused.intersection(players(bus)):
                if status(bus, owner) == "Paused" and state() == ("idle", stamp):
                    call(bus, owner, PLAYER, "Play")


if __name__ == "__main__":
    main()

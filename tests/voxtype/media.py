"""Exercise the playback hook without D-Bus, an audio device or real time."""
import os
from pathlib import Path
import runpy
import tempfile
from types import SimpleNamespace
from unittest.mock import Mock

HELPER = Path(__file__).resolve().parents[2] / "bin/linux/hyprdots-voxtype-media.py"
STEREO = ("speaker", "a2dp-sink")
HEADSET = ("speaker", "headset-head-unit")
OTHER = ("headphones", "a2dp-sink")
LOCAL = ("analog", "local")
NORMAL = {0: "recording", 2: "transcribing", 3: "idle"}
SWITCH = {0: STEREO, 0.5: HEADSET, 4: None, 4.4: STEREO}


def check(name, phases=NORMAL, routes=SWITCH, *, initial="Playing", intervention=None,
          replaced=False, expected=("Pause", "Play")):
    now = 0
    playback = {"music": initial, "video": "Paused", "new": "Paused"}
    events = []

    def sleep(duration):
        nonlocal now
        now = round(now + duration, 3)

    def sample(timeline):
        stamp = max(t for t in timeline if t <= now)
        return timeline[stamp], stamp

    def players(bus):
        return ["new"] if replaced and now > 0.2 else ["music", "music", "video"]

    def status(bus, owner):
        if owner == "music" and intervention and now >= 1:
            return intervention
        return playback[owner]

    def call(bus, owner, interface, command):
        events.append((owner, command))
        if command == "Play":
            assert sample(phases)[0] == "idle", name
            assert now >= max(max(phases), max(routes)) + 0.44, name
        playback[owner] = "Playing" if command == "Play" else "Paused"
        return ()

    with tempfile.TemporaryDirectory() as runtime:
        os.environ["XDG_RUNTIME_DIR"] = runtime
        (Path(runtime) / "voxtype").mkdir()
        main = runpy.run_path(HELPER)["main"]
        main.__globals__.update(
            time=SimpleNamespace(monotonic=lambda: now, sleep=sleep),
            Gio=Mock(), players=players, route=lambda: sample(routes)[0],
            status=status, call=call, state=lambda: sample(phases),
        )
        main()
    assert events == [("music", command) for command in expected], (name, events)


check("late stereo")
check("late transcription", {0: "recording", 2: "transcribing", 6: "idle"})
check("already paused", initial="Paused", expected=())
check("stopped", initial="Stopped", expected=())
check("speaker changed", routes={**SWITCH, 4.4: OTHER}, expected=("Pause",))
check("speaker disconnected", routes={**SWITCH, 4.4: None}, expected=("Pause",))
check("headset stuck", routes={0: STEREO, 0.5: HEADSET}, expected=("Pause",))
check("unknown route", routes={0: None}, expected=())
check("session replaced", replaced=True, expected=("Pause",))
check("manual resume", intervention="Playing", expected=("Pause",))
check("manual stop", intervention="Stopped", expected=("Pause",))
check("second dictation", {**NORMAL, 4.65: "recording", 6: "transcribing", 7: "idle"},
      {**SWITCH, 5: HEADSET, 7.5: STEREO})
check("cancel", {0: "recording", 1: "idle"}, {0: STEREO, 0.5: HEADSET, 3: STEREO})
check("fixed headset", routes={0: HEADSET})
check("local output", routes={0: LOCAL})
check("timeout", {0: "recording", 60: "transcribing"}, expected=("Pause",))
check("daemon stopped", {0: "recording", 2: "stopped"}, expected=("Pause",))
check("idle hook", {0: "idle"}, expected=())
print("PASS: Voxtype holds only playing sessions through transcription and output changes")

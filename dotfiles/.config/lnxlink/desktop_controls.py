"""LNXLink controls for the Fedora desktop's displays and default audio sink."""

import logging
import os
import re
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from time import monotonic


logger = logging.getLogger("lnxlink")
SINK = "@DEFAULT_AUDIO_SINK@"
NUMEN_MODE = os.environ.get("NUMEN_MODE_CONTROL", "numen-mode")
VOICE_ACTIVITY = "Voice Activity"
VOICE_INPUT_MODE = "Voice Input Mode"
MONITORS = {
    "Left Monitor Brightness": "DP-2",
    "Center Monitor Brightness": "DP-1",
    "Right Monitor Brightness": "HDMI-A-1",
}
SWITCHES = {
    "Speaker Mute": ("wpctl", "get-volume", SINK),
    "Night Mode": ("dms", "ipc", "call", "night", "status"),
    "Head Tracking": (os.environ.get("HEAD_TRACKING_CONTROL", "head-tracking"), "status"),
    "Numen Assist Pause": (NUMEN_MODE, "assist-status"),
}
TOPICS = {name.lower().replace(" ", "_"): name for name in MONITORS | SWITCHES}


def command(*args):
    return subprocess.check_output(args, text=True, timeout=8).strip()


def voice_input_mode():
    if command(NUMEN_MODE, "awake-status") == "ON":
        return "numen"
    runtime = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"))
    try:
        recording = (runtime / "voxtype/state").read_text().strip() in ("preparing", "recording", "streaming")
    except FileNotFoundError:
        recording = False
    if recording and command("systemctl", "--user", "show", "voxtype", "-p", "ActiveState", "--value") == "active":
        return "dictation"
    return "idle"


def ddc(connector, *args):
    for path in Path("/sys/class/drm").glob(f"card*-{connector}/edid"):
        with path.open("rb") as edid_file:
            edid = edid_file.read(128)
        if len(edid) == 128:
            return command("ddcutil", "--edid", edid.hex(), "--terse", *args)
    raise ValueError(f"No EDID for {connector}")


def read_brightness(name):
    output = ddc(MONITORS[name], "getvcp", "10")
    match = re.search(r"^VCP 10 C ([0-9]+) ([0-9]+)$", output, re.MULTILINE)
    if match:
        current, maximum = map(int, match.groups())
        if maximum > 0 and current <= maximum:
            return current, maximum
    raise ValueError(f"Invalid DDC brightness for {name}: {output}")


class Addon:
    def __init__(self, lnxlink):
        self.name = "desktop_controls"
        self.lnxlink = lnxlink
        # Serialize DDC access off LNXLink's fast audio polling loop.
        self.ddc_worker = ThreadPoolExecutor(max_workers=1)
        self.brightness_poll = None
        self.next_brightness_poll = 0

    def exposed_controls(self):
        controls = {
            name: {"type": "number", "min": 0, "max": 100, "unit": "%", "subtopic": True}
            for name in MONITORS
        }
        controls.update({name: {"type": "switch", "subtopic": True} for name in SWITCHES})
        controls[VOICE_ACTIVITY] = {"type": "binary_sensor", "subtopic": True}
        controls[VOICE_INPUT_MODE] = {"type": "sensor", "subtopic": True}
        return controls

    def publish(self, name, state, force_update=False):
        topic = name.lower().replace(" ", "_")
        self.lnxlink.run_module(f"{self.name}/{topic}", state, force_update=force_update)

    def publish_brightness(self, name, force_update=False):
        current, maximum = read_brightness(name)
        self.publish(name, round(100 * current / maximum), force_update)

    def poll_brightness(self, force_update):
        for name in MONITORS:
            try:
                self.publish_brightness(name, force_update)
            except (OSError, subprocess.SubprocessError, ValueError) as error:
                logger.warning("Could not read %s: %s", name, error)

    def read_switch(self, name, force_update=False):
        output = command(*SWITCHES[name])
        if name == "Speaker Mute" and output.startswith("Volume: "):
            enabled = "[MUTED]" in output
        elif name == "Night Mode" and output.split("\n", 1)[0] in (
            "Night mode: enabled",
            "Night mode: disabled",
        ):
            enabled = output.startswith("Night mode: enabled")
        elif name == "Head Tracking":
            enabled = output in ("starting", "tracking", "waiting", "dictating")
        elif name == "Numen Assist Pause" and output in ("ON", "OFF"):
            enabled = output == "ON"
        else:
            raise ValueError(f"Unexpected state for {name}: {output}")
        self.publish(name, "ON" if enabled else "OFF", force_update)

    def get_info(self, force_update=False):
        try:
            mode = voice_input_mode()
            self.publish(VOICE_ACTIVITY, "OFF" if mode == "idle" else "ON", force_update)
            self.publish(VOICE_INPUT_MODE, mode, force_update)
        except (OSError, subprocess.SubprocessError) as error:
            logger.warning("Could not read voice activity: %s", error)
        now = monotonic()
        poll_idle = self.brightness_poll is None or self.brightness_poll.done()
        if poll_idle and (force_update or now >= self.next_brightness_poll):
            self.next_brightness_poll = now + 30
            self.brightness_poll = self.ddc_worker.submit(self.poll_brightness, force_update)
        for name in SWITCHES:
            try:
                self.read_switch(name, force_update)
            except (OSError, subprocess.SubprocessError, ValueError) as error:
                logger.warning("Could not read %s: %s", name, error)
        return {}

    def set_brightness(self, name, percent):
        _, maximum = read_brightness(name)
        ddc(MONITORS[name], "--verify", "setvcp", "10", str(round(percent * maximum / 100)))
        self.publish_brightness(name)

    def start_control(self, topic, data):
        if len(topic) != 2 or topic[1] not in TOPICS:
            return
        name = TOPICS[topic[1]]
        if name in MONITORS:
            if type(data) not in (int, float) or not 0 <= data <= 100:
                return
            self.ddc_worker.submit(self.set_brightness, name, data).result()
        elif data in ("ON", "OFF"):
            if name == "Speaker Mute":
                command("wpctl", "set-mute", SINK, "1" if data == "ON" else "0")
            elif name == "Head Tracking":
                command(SWITCHES[name][0], "on" if data == "ON" else "off")
            elif name == "Numen Assist Pause":
                command(SWITCHES[name][0], "assist-pause" if data == "ON" else "assist-resume")
            else:
                command("dms", "ipc", "call", "night", "enable" if data == "ON" else "disable")
            self.read_switch(name)

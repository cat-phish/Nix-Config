# /// script
# requires-python = ">=3.12"
# dependencies = ["mediapipe==0.10.35"]
# ///

"""Preview calibrated head direction from the eMeet webcam in a terminal."""

import argparse
import curses
import fcntl
import json
import math
import os
import subprocess
import sys
import time
from contextlib import ExitStack
from pathlib import Path
from tempfile import NamedTemporaryFile


NO_FACE = "No reliable face"
DIRECTIONS = ("Left", "Center", "Right")
OUTPUTS = dict(zip(DIRECTIONS, ("DP-2", "DP-1", "HDMI-A-1")))
KEY_F8 = 66
KEY_STATE_BYTES = KEY_F8 // 8 + 1
# EVIOCGKEY reads current key state, without subscribing to keyboard events.
EVIOCGKEY = (2 << 30) | (KEY_STATE_BYTES << 16) | (ord("E") << 8) | 0x18


def classify(yaw, pitch, poses):
    center_yaw, center_pitch = poses["Center"]
    if abs(pitch - center_pitch) > 18:
        return NO_FACE

    left = poses["Left"][0] - center_yaw
    delta = yaw - center_yaw
    side = "Left" if delta * left > 0 else "Right"
    fraction = abs(delta / (poses[side][0] - center_yaw))
    if fraction <= 0.40:
        return "Center"
    if fraction >= 0.60:
        return side
    return None  # Keep the current direction in the gap between poses.


class Dwell:
    def __init__(self, delay_ms=200):
        self.delay_ms = delay_ms
        self.direction = NO_FACE
        self.pending = None
        self.since = 0

    def update(self, candidate, now_ms):
        if candidate == NO_FACE:
            self.direction = NO_FACE
        if candidate != self.pending:
            self.pending, self.since = candidate, now_ms
        elif candidate is not None and now_ms - self.since >= self.delay_ms:
            self.direction = candidate
        return self.direction


class FocusTrial:
    def __init__(self):
        self.dwell = None
        self.attempted = None
        self.switched = False

    def update(self, held, candidate, now_ms, switch):
        if not held:
            self.dwell = None
            self.attempted = None
            self.switched = False
            return
        if self.switched:
            return
        if self.dwell is None:
            self.dwell = Dwell()
        stable = self.dwell.update(candidate, now_ms)
        if stable == candidate and stable in OUTPUTS and stable != self.attempted:
            self.attempted = stable
            self.switched = switch(OUTPUTS[stable])


def f8_held(keyboards):
    for keyboard in keyboards:
        try:
            state = fcntl.ioctl(keyboard, EVIOCGKEY, bytes(KEY_STATE_BYTES))
        except OSError:
            continue
        if state[KEY_F8 // 8] & (1 << (KEY_F8 % 8)):
            return True
    return False


def focus_output(output, keyboards):
    current = subprocess.check_output(["niri", "msg", "--json", "focused-output"], timeout=1)
    if json.loads(current)["name"] == output or not f8_held(keyboards):
        return False
    subprocess.run(["niri", "msg", "action", "focus-monitor", output], check=True, timeout=1)
    return True


def camera_path():
    cameras = sorted(Path("/dev/v4l/by-id").glob("*eMeet_C960*-video-index0"))
    if len(cameras) != 1:
        raise RuntimeError("Expected one eMeet C960. Check its USB connection.")
    return cameras[0]


def camera_error(path):
    if not path.exists():
        return "Camera disconnected"
    try:
        busy = subprocess.run(["fuser", "-s", str(path.resolve())], capture_output=True, timeout=2)
        if busy.returncode == 0:
            return "Camera busy"
    except (OSError, subprocess.SubprocessError):
        pass
    return "Camera unavailable or in use"


def open_camera(cv2):
    path = camera_path()
    camera = cv2.VideoCapture(str(path), cv2.CAP_V4L2)
    if not camera.isOpened():
        camera.release()
        raise RuntimeError(camera_error(path))
    camera.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*"MJPG"))
    camera.set(cv2.CAP_PROP_FRAME_WIDTH, 640)
    camera.set(cv2.CAP_PROP_FRAME_HEIGHT, 480)
    camera.set(cv2.CAP_PROP_BUFFERSIZE, 1)
    return camera


def pose_angles(matrix):
    # The rotation's third column points forward from the face.
    x, y, z = matrix[:3, 2]
    return math.degrees(math.atan2(x, z)), math.degrees(math.atan2(y, math.hypot(x, z)))


def calibrated(poses):
    if poses.keys() != set(DIRECTIONS):
        return False
    if any(len(angles) != 2 or not all(math.isfinite(angle) for angle in angles) for angles in poses.values()):
        return False
    center = poses["Center"][0]
    left, right = (poses[direction][0] - center for direction in ("Left", "Right"))
    return left * right < 0 and min(abs(left), abs(right)) >= 8


def calibration_path():
    config = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    return config / "head-tracking" / "calibration.json"


def load_calibration(path):
    try:
        poses = json.loads(path.read_text())
        if calibrated(poses):
            return poses
    except (OSError, ValueError, TypeError, AttributeError):
        pass
    raise RuntimeError("Calibration required. Use Recalibrate in the tray menu.")


def save_calibration(path, poses):
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = None
    try:
        with NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as file:
            temporary = Path(file.name)
            json.dump(poses, file)
        temporary.replace(path)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


def detect_angles(frame, now_ms, landmarker, cv2, mp):
    rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
    result = landmarker.detect_for_video(mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb), now_ms)
    matrices = result.facial_transformation_matrixes
    return pose_angles(matrices[0]) if matrices else None


def preview(screen, camera, landmarker, cv2, mp, keyboards, save_path):
    curses.curs_set(0)
    screen.nodelay(True)
    poses = {}
    dwell = Dwell()
    focus = FocusTrial()
    message = "Sit normally and save all three directions."

    while True:
        key = screen.getch()
        if key in (ord("q"), ord("Q"), 27):
            return

        ok, frame = camera.read()
        if not ok:
            raise RuntimeError("The eMeet stopped returning frames.")
        now_ms = time.monotonic_ns() // 1_000_000
        angles = detect_angles(frame, now_ms, landmarker, cv2, mp)

        if key in (ord("r"), ord("R")):
            poses.clear()
            dwell = Dwell()
            focus = FocusTrial()
            message = "Calibration cleared."
        if ord("1") <= key <= ord("3"):
            if angles is None:
                message = "Face the selected monitor and try again when a face is detected."
            else:
                direction = DIRECTIONS[key - ord("1")]
                poses[direction] = angles
                dwell = Dwell()
                focus = FocusTrial()
                message = f"Saved {direction.lower()}."
                if save_path and calibrated(poses):
                    save_calibration(save_path, poses)
                    message = "Calibration saved. Press Q to close this window."

        label = NO_FACE if angles is None else "Calibrating"
        candidate = NO_FACE
        if len(poses) == 3:
            if not calibrated(poses):
                message = "Turn your head farther toward each side monitor and save again."
            else:
                candidate = classify(*angles, poses) if angles is not None else NO_FACE
                label = dwell.update(candidate, now_ms)

        focus_status = ""
        if keyboards:
            held = f8_held(keyboards)
            focus.update(held, candidate, now_ms, lambda output: focus_output(output, keyboards))
            if focus.switched:
                focus_status = "Focus switched. Release F8 to rearm."
            else:
                focus_status = "Focus armed" if held else "Hold F8 to arm monitor focus."

        progress = "  ".join(f"{name}: {'saved' if name in poses else 'pending'}" for name in DIRECTIONS)
        lines = (
            "eMeet C960 head direction preview",
            "1 Save left   2 Save center   3 Save right   R Reset   Q Quit",
            progress,
            "",
            f"Direction: {label}",
            f"Yaw: {angles[0]:+.1f} deg   Pitch: {angles[1]:+.1f} deg" if angles else "",
            message,
            focus_status,
        )
        height, width = screen.getmaxyx()
        screen.erase()
        for row, line in enumerate(lines[:height]):
            screen.addnstr(row, 0, line, width - 1)
        screen.refresh()


class ContinuousFocus:
    def __init__(self):
        self.dwell = Dwell(275)
        self.previous = NO_FACE
        self.last_frame_ms = None
        self.missing_since_ms = None

    def update(self, candidate, now_ms, *, face_visible):
        if self.last_frame_ms is not None and now_ms - self.last_frame_ms > 250:
            self.previous = self.dwell.update(NO_FACE, now_ms)
        self.last_frame_ms = now_ms

        # A detected face can still be pitched down too far to select a monitor.
        if self.missing_since_ms is not None and now_ms - self.missing_since_ms >= 3000:
            self.previous = NO_FACE
        if face_visible:
            self.missing_since_ms = None
        elif self.missing_since_ms is None:
            self.missing_since_ms = now_ms

        stable = self.dwell.update(candidate, now_ms)
        if stable != candidate or stable not in OUTPUTS or stable == self.previous:
            return None
        previous, self.previous = self.previous, stable
        if previous != NO_FACE:
            return OUTPUTS[stable]
        return None


def require_unlocked_session():
    state = subprocess.check_output(["dms", "ipc", "call", "lock", "isLocked"], text=True, timeout=1)
    swaylock = subprocess.run(["pgrep", "-x", "-u", str(os.getuid()), "swaylock"], capture_output=True, timeout=1)
    if state.strip() != "false" or swaylock.returncode != 1:
        raise RuntimeError("Desktop locked or lock status unavailable")


def dictation_busy(state_file):
    try:
        return state_file.read_bytes().strip() != b"idle"
    except FileNotFoundError:
        return False
    except OSError:
        return True


def run_continuous(camera, landmarker, cv2, mp, poses, set_status, dictation_state):
    follow = None
    dark_since = None
    check_lock_at = 0
    while True:
        ok, frame = camera.read()
        if not ok:
            path = camera_path()
            camera.release()
            raise RuntimeError(camera_error(path))
        now_ms = time.monotonic_ns() // 1_000_000
        if now_ms >= check_lock_at:
            require_unlocked_session()
            check_lock_at = now_ms + 350

        # Sample luminance across the frame so a dark corner alone cannot pause capture.
        sample = cv2.cvtColor(frame[::12, ::12], cv2.COLOR_BGR2GRAY)
        dark = (sample < 22).mean() >= 0.98
        if dark:
            if dark_since is None:
                dark_since = now_ms
                follow = None
            if now_ms - dark_since >= 2000:
                raise RuntimeError("Camera dark or covered")
        else:
            dark_since = None

        if dictation_busy(dictation_state):
            follow = None
            set_status("dictating")
            continue
        if follow is None:
            follow = ContinuousFocus()

        angles = None if dark else detect_angles(frame, now_ms, landmarker, cv2, mp)
        candidate = classify(*angles, poses) if angles is not None else NO_FACE
        now_ms = time.monotonic_ns() // 1_000_000
        output = follow.update(candidate, now_ms, face_visible=angles is not None)
        if output is not None:
            require_unlocked_session()
            if dictation_busy(dictation_state):
                follow = None
                set_status("dictating")
                continue
            subprocess.run(["niri", "msg", "action", "focus-monitor", output], check=True, timeout=1)
        set_status("waiting" if candidate == NO_FACE else "tracking")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--focus", action="store_true", help="Hold F8 to switch monitors on Fedora desktop.")
    mode.add_argument("--calibrate", action="store_true", help="Save desk poses for hands-free tracking.")
    mode.add_argument("--continuous", type=Path, metavar="STATUS_FILE", help="Enable hands-free monitor focus.")
    args = parser.parse_args()

    last_status = None

    def set_status(status):
        nonlocal last_status
        if status != last_status:
            temporary = args.continuous.with_suffix(".tmp")
            temporary.write_text(status + "\n")
            temporary.replace(args.continuous)
            last_status = status

    try:
        if args.continuous:
            poses = load_calibration(calibration_path())
            require_unlocked_session()

        import cv2
        import mediapipe as mp

        cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
        model = Path(os.environ.get("HEAD_TRACKING_MODEL") or cache / "head-tracking-preview" / "face_landmarker.task")
        if not model.is_file():
            raise RuntimeError(f"Model missing at {model}. See docs/echo-show-camera-plan.md.")
        vision = mp.tasks.vision
        options = vision.FaceLandmarkerOptions(
            base_options=mp.tasks.BaseOptions(model_asset_path=str(model)),
            running_mode=vision.RunningMode.VIDEO,
            min_face_presence_confidence=0.6,
            output_facial_transformation_matrixes=True,
        )
        with ExitStack() as stack:
            keyboards = []
            if args.focus:
                paths = set(Path("/dev/input/by-id").glob("*event-kbd"))
                paths.update(Path("/dev/input/by-path").glob("*event-kbd"))
                for path in sorted({path.resolve() for path in paths}):
                    try:
                        keyboards.append(stack.enter_context(path.open("rb")))
                    except OSError:
                        continue
                if not keyboards:
                    raise RuntimeError("No readable keyboard devices. Check access to the input group.")
            landmarker = stack.enter_context(vision.FaceLandmarker.create_from_options(options))
            camera = open_camera(cv2)
            stack.callback(camera.release)
            if args.continuous:
                dictation_state = args.continuous.parent / "voxtype" / "state"
                run_continuous(camera, landmarker, cv2, mp, poses, set_status, dictation_state)
            else:
                save_path = calibration_path() if args.calibrate else None
                curses.wrapper(preview, camera, landmarker, cv2, mp, keyboards, save_path)
    except (RuntimeError, OSError, subprocess.SubprocessError) as error:
        if args.continuous:
            set_status(f"paused: {error}")
            subprocess.run(["notify-send", "Head tracking paused", str(error)], check=False, timeout=2)
            print(error, file=sys.stderr)
            return
        raise SystemExit(str(error)) from error
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()

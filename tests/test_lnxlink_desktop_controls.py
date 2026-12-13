import importlib.util
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, call, patch


source = Path(__file__).resolve().parents[1] / "dotfiles/.config/lnxlink/desktop_controls.py"
spec = importlib.util.spec_from_file_location("desktop_controls", source)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class DesktopControlsTest(unittest.TestCase):
    def test_voice_activity_covers_overlapping_inputs_and_ignores_stale_recording(self):
        link = Mock()
        addon = module.Addon(link)
        self.addCleanup(addon.ddc_worker.shutdown)
        self.assertEqual(addon.exposed_controls()[module.VOICE_ACTIVITY]["type"], "binary_sensor")
        self.assertEqual(addon.exposed_controls()[module.VOICE_INPUT_MODE]["type"], "sensor")

        status = {
            ("systemctl", "--user", "show", "voxtype", "-p", "ActiveState", "--value"): "active",
            (module.NUMEN_MODE, "awake-status"): "OFF",
        }
        with TemporaryDirectory() as directory, patch.dict(module.os.environ, {"XDG_RUNTIME_DIR": directory}), \
                patch.object(module, "command", side_effect=lambda *args: status[args]), \
                patch.object(addon, "read_switch"), patch.object(addon, "poll_brightness"):
            state_file = Path(directory) / "voxtype/state"
            addon.get_info()  # Voxtype has not created the state file yet.
            state_file.parent.mkdir()
            state_file.write_text("preparing\n")
            addon.get_info()
            state_file.write_text("recording\n")
            addon.get_info()
            status[(module.NUMEN_MODE, "awake-status")] = "ON"
            addon.get_info()
            state_file.write_text("transcribing\n")
            addon.get_info()
            status[(module.NUMEN_MODE, "awake-status")] = "OFF"
            addon.get_info()
            state_file.write_text("recording\n")
            status[("systemctl", "--user", "show", "voxtype", "-p", "ActiveState", "--value")] = "failed"
            addon.get_info()

            addon.start_control(["desktop_controls", "voice_activity"], "ON")

        self.assertEqual(link.run_module.call_args_list, [
            published
            for mode in ("idle", "dictation", "dictation", "numen", "numen", "idle", "idle")
            for published in (
                call("desktop_controls/voice_activity", "OFF" if mode == "idle" else "ON", force_update=False),
                call("desktop_controls/voice_input_mode", mode, force_update=False),
            )
        ])

    def test_numen_pause_allows_only_fixed_actions(self):
        link = Mock()
        addon = module.Addon(link)
        self.addCleanup(addon.ddc_worker.shutdown)
        topic = ["desktop_controls", "numen_assist_pause"]
        control = module.SWITCHES["Numen Assist Pause"][0]

        with patch.object(module, "command", side_effect=["", "ON", "", "OFF"]) as command:
            addon.start_control(topic, "wake")
            addon.start_control(topic, "ON")
            addon.start_control(topic, "OFF")

        self.assertEqual(command.call_args_list, [
            call(control, "assist-pause"), call(control, "assist-status"),
            call(control, "assist-resume"), call(control, "assist-status"),
        ])
        self.assertEqual(link.run_module.call_args_list, [
            call("desktop_controls/numen_assist_pause", "ON", force_update=False),
            call("desktop_controls/numen_assist_pause", "OFF", force_update=False),
        ])

    def test_head_tracking_uses_fixed_commands_and_reports_actual_state(self):
        link = Mock()
        addon = module.Addon(link)
        self.addCleanup(addon.ddc_worker.shutdown)
        topic = ["desktop_controls", "head_tracking"]
        control = module.SWITCHES["Head Tracking"][0]

        with patch.object(module, "command", side_effect=["", "waiting", "dictating", "paused: Camera busy", "", "off"]) as command:
            addon.start_control(topic, "toggle")
            addon.start_control(topic, "ON")
            addon.read_switch("Head Tracking")
            addon.read_switch("Head Tracking")
            addon.start_control(topic, "OFF")

        self.assertEqual(command.call_args_list, [
            call(control, "on"), call(control, "status"), call(control, "status"), call(control, "status"),
            call(control, "off"), call(control, "status"),
        ])
        self.assertEqual(link.run_module.call_args_list, [
            call("desktop_controls/head_tracking", "ON", force_update=False),
            call("desktop_controls/head_tracking", "ON", force_update=False),
            call("desktop_controls/head_tracking", "OFF", force_update=False),
            call("desktop_controls/head_tracking", "OFF", force_update=False),
        ])

    def test_brightness_validates_payload_and_publishes_readback(self):
        link = Mock()
        addon = module.Addon(link)
        self.addCleanup(addon.ddc_worker.shutdown)
        topic = ["desktop_controls", "left_monitor_brightness"]

        with patch.object(module, "ddc", side_effect=["VCP 10 C 50 200", "", "VCP 10 C 110 200"]) as ddc:
            for value in (-1, 101, True, "56", float("nan")):
                addon.start_control(topic, value)
            ddc.assert_not_called()

            addon.start_control(topic, 56)

        self.assertEqual(
            ddc.call_args_list,
            [
                call("DP-2", "getvcp", "10"),
                call("DP-2", "--verify", "setvcp", "10", "112"),
                call("DP-2", "getvcp", "10"),
            ],
        )
        link.run_module.assert_called_once_with(
            "desktop_controls/left_monitor_brightness", 55, force_update=False
        )


if __name__ == "__main__":
    unittest.main()

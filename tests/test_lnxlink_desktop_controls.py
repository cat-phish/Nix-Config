import importlib.util
from pathlib import Path
import unittest
from unittest.mock import Mock, call, patch


source = Path(__file__).resolve().parents[1] / "dotfiles/.config/lnxlink/desktop_controls.py"
spec = importlib.util.spec_from_file_location("desktop_controls", source)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class DesktopControlsTest(unittest.TestCase):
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

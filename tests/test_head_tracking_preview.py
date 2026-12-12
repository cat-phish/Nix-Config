import runpy
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import MagicMock, Mock, patch


source = Path(__file__).resolve().parents[1] / "dotfiles/.scripts/head-tracking-preview.py"
preview = runpy.run_path(str(source))
classify = preview["classify"]
NO_FACE = preview["NO_FACE"]


class HeadTrackingPreviewTest(unittest.TestCase):
    def test_voxtype_state_inhibits_focus_until_idle(self):
        with TemporaryDirectory() as directory:
            state = Path(directory) / "state"
            busy = preview["dictation_busy"]
            self.assertFalse(busy(state))
            for phase in ("recording", "streaming", "transcribing", ""):
                state.write_text(phase)
                self.assertTrue(busy(state), phase)
            state.write_text("idle\n")
            self.assertFalse(busy(state))

    def test_dictation_blocks_focus_and_resets_the_baseline_afterward(self):
        run = preview["run_continuous"]
        camera = Mock()
        camera.read.side_effect = [(True, MagicMock())] * 3
        cv2 = MagicMock()
        darkness = Mock()
        darkness.mean.return_value = 0.0
        cv2.cvtColor.return_value.__lt__.return_value = darkness
        pending = Mock()
        pending.update.return_value = "DP-2"
        resumed = Mock()
        resumed.update.return_value = None
        follow = Mock(side_effect=[pending, resumed])
        focus_command = Mock()
        status = Mock()
        mocks = {
            "ContinuousFocus": follow,
            "classify": Mock(return_value="Left"),
            "detect_angles": Mock(return_value=(-20, 0)),
            "dictation_busy": Mock(side_effect=[True, False, True, False]),
            "require_unlocked_session": Mock(),
            "subprocess": focus_command,
        }

        with patch.dict(run.__globals__, mocks), self.assertRaises(StopIteration):
            run(camera, Mock(), cv2, Mock(), {}, status, Path("/voxtype/state"))

        focus_command.run.assert_not_called()
        resumed.update.assert_called_once()
        self.assertEqual([call.args for call in status.call_args_list], [("dictating",), ("dictating",), ("tracking",)])

    def test_continuous_focus_baselines_after_enable_missing_face_and_stall(self):
        focus = preview["ContinuousFocus"]()

        def hold(direction, start):
            results = [focus.update(direction, start + offset, face_visible=True) for offset in (0, 100, 200, 280)]
            self.assertEqual(results[:-1], [None, None, None])
            return results[-1]

        self.assertIsNone(hold("Center", 0))
        self.assertEqual(hold("Right", 300), "HDMI-A-1")
        self.assertIsNone(hold("Right", 600))
        self.assertIsNone(focus.update("Left", 900, face_visible=True))
        self.assertIsNone(focus.update(None, 1010, face_visible=True))
        self.assertIsNone(focus.update(NO_FACE, 1150, face_visible=False))
        self.assertEqual(hold("Left", 1180), "DP-2")
        self.assertIsNone(hold("Center", 2000))
        self.assertEqual(hold("Left", 2300), "DP-2")

    def test_look_down_preserves_direction_but_sustained_absence_resets_it(self):
        focus = preview["ContinuousFocus"]()

        def hold(direction, start):
            return [focus.update(direction, now, face_visible=True) for now in range(start, start + 301, 100)]

        self.assertEqual(hold("Center", 0), [None] * 4)
        for now in range(400, 4500, 100):
            self.assertIsNone(focus.update(NO_FACE, now, face_visible=True))
        self.assertEqual(hold("Right", 4500), [None, None, None, "HDMI-A-1"])

        for now in range(4900, 8100, 100):
            self.assertIsNone(focus.update(NO_FACE, now, face_visible=False))
        self.assertEqual(hold("Center", 8100), [None] * 4)
        self.assertEqual(hold("Left", 8500), [None, None, None, "DP-2"])

    def test_load_calibration_requires_three_distinct_poses(self):
        with TemporaryDirectory() as directory:
            path = Path(directory) / "calibration.json"
            with self.assertRaises(RuntimeError):
                preview["load_calibration"](path)
            path.write_text('{"Left": [20, 0], "Center": [0, 0], "Right": [30, 0]}')
            with self.assertRaises(RuntimeError):
                preview["load_calibration"](path)
            poses = {"Left": [-30, 3], "Center": [0, 5], "Right": [25, 1]}
            preview["save_calibration"](path, poses)
            self.assertEqual(preview["load_calibration"](path), poses)

    def test_sustained_dark_frames_stop_the_tracker(self):
        run = preview["run_continuous"]
        camera = Mock()
        camera.read.return_value = (True, MagicMock())
        cv2 = MagicMock()
        darkness = Mock()
        darkness.mean.return_value = 1.0
        cv2.cvtColor.return_value.__lt__.return_value = darkness
        clock = Mock()
        clock.monotonic_ns.side_effect = (0, 0, 900_000_000, 900_000_000, 2_100_000_000)
        status = Mock()

        with patch.dict(run.__globals__, time=clock, require_unlocked_session=Mock(), detect_angles=Mock()) as globals_:
            with self.assertRaisesRegex(RuntimeError, "Camera dark or covered"):
                run(camera, Mock(), cv2, Mock(), {}, status, Path("/missing-voxtype-state"))
            globals_["detect_angles"].assert_not_called()

        self.assertEqual([call.args for call in status.call_args_list], [("waiting",), ("waiting",)])

    def test_camera_capture_failure_reports_busy_when_the_device_has_an_owner(self):
        camera_error = preview["camera_error"]
        device = Mock()
        device.exists.return_value = True
        device.resolve.return_value = Path("/dev/video0")
        runner = Mock()
        runner.run.return_value.returncode = 0

        with patch.dict(camera_error.__globals__, subprocess=runner):
            self.assertEqual(camera_error(device), "Camera busy")

        runner.run.assert_called_once_with(["fuser", "-s", "/dev/video0"], capture_output=True, timeout=2)

    def test_calibration_maps_either_yaw_sign_and_ignores_looking_down(self):
        for sign in (-1, 1):
            poses = {"Left": (-30 * sign, 5), "Center": (0, 5), "Right": (20 * sign, 5)}
            self.assertEqual(classify(-30 * sign, 5, poses), "Left")
            self.assertEqual(classify(20 * sign, 5, poses), "Right")
            self.assertEqual(classify(0, 5, poses), "Center")
            self.assertIsNone(classify(10 * sign, 5, poses))
            self.assertEqual(classify(20 * sign, -20, poses), NO_FACE)

    def test_short_glance_does_not_change_pose_and_face_loss_resets_immediately(self):
        dwell = preview["Dwell"]()
        dwell.update("Center", 0)
        self.assertEqual(dwell.update("Center", 200), "Center")
        dwell.update("Left", 220)
        self.assertEqual(dwell.update(None, 350), "Center")
        self.assertEqual(dwell.update("Left", 400), "Center")
        self.assertEqual(dwell.update("Left", 600), "Left")
        self.assertEqual(dwell.update(NO_FACE, 601), NO_FACE)

    def test_focus_requires_a_fresh_hold_and_switches_only_once_per_hold(self):
        focus = preview["FocusTrial"]()
        switch = Mock(return_value=True)
        focus.update(False, "Left", 0, switch)
        focus.update(True, "Left", 300, switch)
        focus.update(True, None, 500, switch)
        focus.update(True, NO_FACE, 600, switch)
        focus.update(True, "Left", 700, switch)
        focus.update(False, "Left", 900, switch)
        switch.assert_not_called()

        focus.update(True, "Right", 950, switch)
        focus.update(True, "Right", 1150, switch)
        focus.update(True, "Center", 1200, switch)
        focus.update(True, "Center", 1500, switch)
        switch.assert_called_once_with("HDMI-A-1")
        focus.update(False, "Center", 1501, switch)
        focus.update(True, "Center", 1502, switch)
        focus.update(True, "Center", 1702, switch)
        self.assertEqual(switch.call_args.args, ("DP-1",))
        self.assertEqual(switch.call_count, 2)

    def test_pose_on_already_focused_output_does_not_use_up_the_hold(self):
        focus = preview["FocusTrial"]()
        switch = Mock(side_effect=[False, True])
        focus.update(True, "Center", 0, switch)
        focus.update(True, "Center", 200, switch)
        focus.update(True, "Center", 250, switch)
        focus.update(True, "Left", 300, switch)
        focus.update(True, "Left", 500, switch)
        self.assertEqual([call.args for call in switch.call_args_list], [("DP-1",), ("DP-2",)])

import signal
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import widgets_backend


class RecordingStateTests(unittest.TestCase):
    def setUp(self):
        widgets_backend._reset_recording_state()

    def test_inactive_when_no_recorder_pid_found(self):
        with mock.patch.object(widgets_backend, "_find_recorder_pids", return_value=[]):
            state = widgets_backend.read_recording_state()
        self.assertEqual(state, {"active": False, "paused": False, "elapsed": 0})

    def test_active_uses_proc_start_time_for_elapsed(self):
        fake_stat = mock.Mock(st_ctime=1000.0)
        with (
            mock.patch.object(widgets_backend, "_find_recorder_pids", return_value=[4321, 9876]),
            mock.patch.object(widgets_backend.os, "stat", return_value=fake_stat) as stat_mock,
            mock.patch.object(widgets_backend.time, "time", return_value=1042.4),
        ):
            state = widgets_backend.read_recording_state()
        self.assertEqual(state, {"active": True, "paused": False, "elapsed": 42})
        stat_mock.assert_called_once_with("/proc/4321")

    def test_pause_freezes_elapsed_and_resume_subtracts_paused_duration(self):
        fake_stat = mock.Mock(st_ctime=1000.0)
        with (
            mock.patch.object(widgets_backend, "_find_recorder_pids", return_value=[4321]),
            mock.patch.object(widgets_backend.os, "stat", return_value=fake_stat),
            mock.patch.object(widgets_backend.os, "kill") as kill_mock,
        ):
            with mock.patch.object(widgets_backend.time, "time", return_value=1010.0):
                self.assertTrue(widgets_backend.toggle_recording_pause())
            kill_mock.assert_called_once_with(4321, signal.SIGUSR2)

            with mock.patch.object(widgets_backend.time, "time", return_value=1025.0):
                state = widgets_backend.read_recording_state()
            self.assertEqual(state, {"active": True, "paused": True, "elapsed": 10})

            with mock.patch.object(widgets_backend.time, "time", return_value=1025.0):
                self.assertFalse(widgets_backend.toggle_recording_pause())

            with mock.patch.object(widgets_backend.time, "time", return_value=1030.0):
                state_after = widgets_backend.read_recording_state()
            self.assertEqual(state_after, {"active": True, "paused": False, "elapsed": 15})

    def test_active_without_proc_entry_still_reports_active(self):
        with (
            mock.patch.object(widgets_backend, "_find_recorder_pids", return_value=[4321]),
            mock.patch.object(widgets_backend.os, "stat", side_effect=OSError("gone")),
        ):
            state = widgets_backend.read_recording_state()
        self.assertEqual(state, {"active": True, "paused": False, "elapsed": 0})


if __name__ == "__main__":
    unittest.main()

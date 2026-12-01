import json
import subprocess
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import backend


def fake_run(streams, returncode=0):
    return mock.Mock(stdout=json.dumps(streams), returncode=returncode)


def stream(app, corked=False, mute=False):
    return {"corked": corked, "mute": mute, "properties": {"application.name": app}}


class AudibleAppsTests(unittest.TestCase):
    def test_only_uncorked_unmuted_streams_count(self):
        streams = [stream("Spotify", corked=True), stream("Google Chrome"), stream("Mpv", mute=True)]
        with mock.patch.object(backend.subprocess, "run", return_value=fake_run(streams)):
            self.assertEqual(backend._audible_apps(), ["Google Chrome"])

    def test_no_streams_means_nothing_audible(self):
        with mock.patch.object(backend.subprocess, "run", return_value=fake_run([])):
            self.assertEqual(backend._audible_apps(), [])

    def test_duplicate_apps_are_collapsed_and_sorted(self):
        streams = [stream("Spotify"), stream("Firefox"), stream("Spotify")]
        with mock.patch.object(backend.subprocess, "run", return_value=fake_run(streams)):
            self.assertEqual(backend._audible_apps(), ["Firefox", "Spotify"])

    def test_binary_name_is_used_when_application_name_is_missing(self):
        item = {"corked": False, "mute": False, "properties": {"application.process.binary": "mpv"}}
        with mock.patch.object(backend.subprocess, "run", return_value=fake_run([item])):
            self.assertEqual(backend._audible_apps(), ["mpv"])

    def test_missing_pactl_returns_unknown(self):
        with mock.patch.object(backend.subprocess, "run", side_effect=FileNotFoundError):
            self.assertIsNone(backend._audible_apps())

    def test_timeout_returns_unknown(self):
        with mock.patch.object(backend.subprocess, "run", side_effect=subprocess.TimeoutExpired("pactl", 2)):
            self.assertIsNone(backend._audible_apps())

    def test_bad_json_returns_unknown(self):
        with mock.patch.object(backend.subprocess, "run", return_value=mock.Mock(stdout="not json", returncode=0)):
            self.assertIsNone(backend._audible_apps())

    def test_non_list_json_returns_unknown(self):
        with mock.patch.object(backend.subprocess, "run", return_value=fake_run({"a": 1})):
            self.assertIsNone(backend._audible_apps())

    def test_non_object_entries_are_skipped(self):
        with mock.patch.object(backend.subprocess, "run", return_value=fake_run([None, "x", stream("Spotify")])):
            self.assertEqual(backend._audible_apps(), ["Spotify"])

    def test_failing_pactl_returns_unknown_not_silence(self):
        with mock.patch.object(backend.subprocess, "run", return_value=mock.Mock(stdout="", returncode=1)):
            self.assertIsNone(backend._audible_apps())


if __name__ == "__main__":
    unittest.main()

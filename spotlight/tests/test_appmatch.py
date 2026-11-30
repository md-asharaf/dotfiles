import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import appmatch


def make_app(name, classes, icon, app_id=""):
    return {"name": name, "classes": set(classes), "icon": icon, "app_id": app_id, "desktop_file": f"{name}.desktop"}


def make_index(*apps):
    index = {}
    for app in apps:
        for key in app["classes"]:
            index.setdefault(key, app)
        appmatch.register_app(index, app)
    return index


class NormalizeTests(unittest.TestCase):
    def test_strips_everything_but_letters_and_digits(self):
        self.assertEqual(appmatch.normalize("Antigravity IDE"), "antigravityide")
        self.assertEqual(appmatch.normalize("google-chrome"), "googlechrome")

    def test_exec_app_id(self):
        self.assertEqual(appmatch.exec_app_id("/opt/google/chrome/google-chrome --app-id=abcDEF_12 --x"), "abcDEF_12")
        self.assertEqual(appmatch.exec_app_id("/usr/bin/zeditor %F"), "")


class LookupTests(unittest.TestCase):
    def setUp(self):
        self.antigravity = make_app("Antigravity IDE", {"antigravity-ide"}, "antigravity-ide")
        self.chrome = make_app("Google Chrome", {"google-chrome"}, "google-chrome")
        self.youtube = make_app("YouTube", {"chrome-yt-default"}, "youtube", app_id="yt")
        self.index = make_index(self.antigravity, self.chrome, self.youtube)

    def test_exact_class_wins(self):
        client = {"class": "antigravity-ide", "initialClass": "", "pid": 0}
        self.assertIs(appmatch.lookup(self.index, client), self.antigravity)

    def test_initial_class_is_used(self):
        client = {"class": "other", "initialClass": "antigravity-ide", "pid": 0}
        self.assertIs(appmatch.lookup(self.index, client), self.antigravity)

    def test_display_name_matches_through_normalization(self):
        client = {"class": "Antigravity IDE", "initialClass": "Antigravity IDE", "pid": 0}
        self.assertIs(appmatch.lookup(self.index, client), self.antigravity)

    def test_pwa_on_generic_browser_class_resolves_by_app_id(self):
        client = {"class": "Google-chrome", "initialClass": "Google-chrome", "pid": 42}
        with mock.patch.object(appmatch, "pid_app_id", return_value="yt"):
            self.assertIs(appmatch.lookup(self.index, client), self.youtube)

    def test_plain_browser_window_stays_chrome(self):
        client = {"class": "Google-chrome", "initialClass": "Google-chrome", "pid": 42}
        with mock.patch.object(appmatch, "pid_app_id", return_value=""):
            self.assertIs(appmatch.lookup(self.index, client), self.chrome)

    def test_unknown_class_returns_none(self):
        client = {"class": "mystery", "initialClass": "mystery", "pid": 0}
        self.assertIsNone(appmatch.lookup(self.index, client))

    def test_empty_index_returns_none(self):
        self.assertIsNone(appmatch.lookup(None, {"class": "x"}))


if __name__ == "__main__":
    unittest.main()

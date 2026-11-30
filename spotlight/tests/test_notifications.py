import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import appmatch
import widgets_backend


def index_with_ghostty():
    app = {"name": "Ghostty", "classes": {"com.mitchellh.ghostty"}, "icon": "com.mitchellh.ghostty", "app_id": "", "desktop_file": "g.desktop"}
    index = {"com.mitchellh.ghostty": app}
    appmatch.register_app(index, app)
    return index


class PresentNotifTests(unittest.TestCase):
    def test_caelestia_icon_provider_url_becomes_app_icon(self):
        shown = widgets_backend.present_notif(
            {"appName": "", "appIcon": "", "image": "image://icon/com.mitchellh.ghostty"}, index_with_ghostty()
        )
        self.assertEqual(shown["appIcon"], "com.mitchellh.ghostty")
        self.assertEqual(shown["image"], "")
        self.assertEqual(shown["appName"], "Ghostty")

    def test_screenshot_path_stays_a_thumbnail(self):
        shown = widgets_backend.present_notif(
            {"appName": "caelestia-cli", "appIcon": "", "image": "image://icon//home/u/shot.png"}, index_with_ghostty()
        )
        self.assertEqual(shown["image"], "image://icon//home/u/shot.png")
        self.assertEqual(shown["appIcon"], "")

    def test_bare_theme_name_in_image_moves_to_icon(self):
        shown = widgets_backend.present_notif({"appName": "System", "appIcon": "", "image": "com.mitchellh.ghostty"}, index_with_ghostty())
        self.assertEqual(shown["appIcon"], "com.mitchellh.ghostty")
        self.assertEqual(shown["image"], "")

    def test_explicit_icon_and_real_image_are_untouched(self):
        shown = widgets_backend.present_notif(
            {"appName": "x", "appIcon": "/usr/share/foo.png", "image": "/tmp/a.png"}, index_with_ghostty()
        )
        self.assertEqual(shown["appIcon"], "/usr/share/foo.png")
        self.assertEqual(shown["image"], "/tmp/a.png")

    def test_notif_key_includes_time_so_repeats_are_distinct(self):
        first = widgets_backend.notif_key({"time": "1", "summary": "a", "body": "b"})
        second = widgets_backend.notif_key({"time": "2", "summary": "a", "body": "b"})
        self.assertNotEqual(first, second)


if __name__ == "__main__":
    unittest.main()

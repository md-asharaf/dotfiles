import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from unittest import mock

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

    def test_should_skip_recording_started_banner_only(self):
        self.assertTrue(widgets_backend.should_skip_toast({"appName": "caelestia-cli", "summary": "Recording started"}))
        self.assertFalse(widgets_backend.should_skip_toast({"appName": "caelestia-cli", "summary": "Recording stopped"}))
        self.assertFalse(widgets_backend.should_skip_toast({"appName": "Screenshot", "summary": "Region Captured"}))

    def test_battery_alerts_fire_once_per_cycle_and_reset(self):
        widgets_backend._BAT_ALERT_STATE["low"] = False
        widgets_backend._BAT_ALERT_STATE["crit"] = False
        sent = []

        def fake_send(u, icon, title, body):
            sent.append((u, title, body))

        with mock.patch.object(widgets_backend, "read_battery", side_effect=[(19, "Discharging"), (18, "Discharging"), (9, "Discharging"), (9, "Discharging"), (50, "Charging"), (18, "Discharging")]):
            self.assertEqual(widgets_backend.check_battery_alerts(fake_send), "low")
            self.assertIsNone(widgets_backend.check_battery_alerts(fake_send))
            self.assertEqual(widgets_backend.check_battery_alerts(fake_send), "critical")
            self.assertIsNone(widgets_backend.check_battery_alerts(fake_send))
            self.assertIsNone(widgets_backend.check_battery_alerts(fake_send))
            self.assertEqual(widgets_backend.check_battery_alerts(fake_send), "low")

        self.assertEqual([x[1] for x in sent], ["Low Battery", "Critical Battery", "Low Battery"])

    def test_parse_bt_signal_and_name(self):
        sig = "/org/bluez/hci0/dev_AA_BB_CC_11_22_33: org.freedesktop.DBus.Properties.PropertiesChanged ('org.bluez.Device1', {'Connected': <true>}, @as [])"
        self.assertEqual(widgets_backend.parse_bt_signal(sig), ("AA:BB:CC:11:22:33", True))
        self.assertIsNone(widgets_backend.parse_bt_signal("/org/bluez/hci0/dev_AA: {'Battery': <90>}"))
        info = "Device AA:BB:CC:11:22:33\n\tName: WH-1000XM5\n\tAlias: My Headphones\n"
        self.assertEqual(widgets_backend.parse_bt_info_name(info, "AA:BB:CC:11:22:33"), "My Headphones")


if __name__ == "__main__":
    unittest.main()

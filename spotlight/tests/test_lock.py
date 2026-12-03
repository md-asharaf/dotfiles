import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import backend
import widgets_backend

CAELESTIA_LOCK = ["caelestia", "shell", "lock", "lock"]


class LockActionTests(unittest.TestCase):
    def test_launcher_lock_entry_uses_caelestia(self):
        entry = next(a for a in backend.SYSTEM_ACTIONS if a["id"] == "sys_lock")
        self.assertEqual(entry["cmd"], CAELESTIA_LOCK)

    def test_menu_lock_action_uses_caelestia(self):
        with mock.patch.object(widgets_backend.extras, "spawn_detached") as spawn:
            widgets_backend.exec_control({"op": "system_action", "action": "lock"})
        spawn.assert_called_once_with(CAELESTIA_LOCK, isolate_scope=False)


if __name__ == "__main__":
    unittest.main()

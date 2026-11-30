import importlib.machinery
import importlib.util
import sys
import unittest
from pathlib import Path

CHECKER = next(
    (
        candidate
        for candidate in (Path.home() / ".local/bin/check-windows", Path(__file__).resolve().parents[2] / "local-bin/check-windows")
        if candidate.is_file()
    ),
    Path.home() / ".local/bin/check-windows",
)
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import appmatch


def load_checker():
    loader = importlib.machinery.SourceFileLoader("check_windows", str(CHECKER))
    spec = importlib.util.spec_from_loader("check_windows", loader)
    module = importlib.util.module_from_spec(spec)
    sys.modules["check_windows"] = module
    loader.exec_module(module)
    return module


class WindowGuardTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mod = load_checker()
        app = {"name": "Zed", "classes": {"dev.zed.zed"}, "icon": "zed", "app_id": "", "desktop_file": "zed.desktop"}
        cls.index = {"dev.zed.zed": app}
        appmatch.register_app(cls.index, app)

    def test_native_matching_window_is_clean(self):
        client = {"class": "dev.zed.Zed", "initialClass": "dev.zed.Zed", "pid": 0, "xwayland": False}
        self.assertEqual(self.mod.problems(client, self.index), [])

    def test_xwayland_window_is_reported(self):
        client = {"class": "dev.zed.Zed", "initialClass": "dev.zed.Zed", "pid": 0, "xwayland": True}
        self.assertEqual(self.mod.problems(client, self.index), ["running on XWayland"])

    def test_unmatched_class_is_reported(self):
        client = {"class": "mystery", "initialClass": "mystery", "pid": 0, "xwayland": False}
        self.assertEqual(self.mod.problems(client, self.index), ["no desktop entry matches this class"])

    def test_both_problems_are_reported_together(self):
        client = {"class": "mystery", "initialClass": "mystery", "pid": 0, "xwayland": True}
        self.assertEqual(len(self.mod.problems(client, self.index)), 2)


if __name__ == "__main__":
    unittest.main()

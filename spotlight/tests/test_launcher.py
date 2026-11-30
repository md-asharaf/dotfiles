import importlib.machinery
import importlib.util
import os
import stat
import sys
import tempfile
import unittest
from pathlib import Path

LAUNCHER = next(
    (
        candidate
        for candidate in (Path.home() / ".local/bin/desktop-focus-launch", Path(__file__).resolve().parents[2] / "local-bin/desktop-focus-launch")
        if candidate.is_file()
    ),
    Path.home() / ".local/bin/desktop-focus-launch",
)


def load_launcher():
    loader = importlib.machinery.SourceFileLoader("desktop_focus_launch", str(LAUNCHER))
    spec = importlib.util.spec_from_loader("desktop_focus_launch", loader)
    module = importlib.util.module_from_spec(spec)
    sys.modules["desktop_focus_launch"] = module
    loader.exec_module(module)
    return module


class LauncherTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mod = load_launcher()

    def make_electron_app(self, root):
        app_dir = Path(root) / "opt" / "demo"
        (app_dir / "bin").mkdir(parents=True)
        (app_dir / "resources").mkdir()
        (app_dir / "resources" / "app.asar").write_text("x")
        binary = app_dir / "bin" / "demo"
        binary.write_text("#!/bin/sh\n")
        binary.chmod(binary.stat().st_mode | stat.S_IXUSR)
        wrapper = Path(root) / "usr" / "bin" / "demo"
        wrapper.parent.mkdir(parents=True)
        wrapper.write_text(f"#!/bin/bash\nexec {binary} \"$@\"\n")
        wrapper.chmod(wrapper.stat().st_mode | stat.S_IXUSR)
        return wrapper, binary

    def test_unwrap_shell_script_follows_exec(self):
        with tempfile.TemporaryDirectory() as root:
            wrapper, binary = self.make_electron_app(root)
            self.assertEqual(self.mod.unwrap_shell_script(str(wrapper)), os.path.realpath(binary))

    def test_unwrap_leaves_real_binaries_alone(self):
        with tempfile.TemporaryDirectory() as root:
            _, binary = self.make_electron_app(root)
            self.assertEqual(self.mod.unwrap_shell_script(str(binary)), str(binary))

    def test_wayland_flag_is_added_for_electron_apps(self):
        with tempfile.TemporaryDirectory() as root:
            wrapper, _ = self.make_electron_app(root)
            argv = self.mod.with_wayland_flag([str(wrapper), "%F"])
            self.assertEqual(argv, [str(wrapper), "--ozone-platform=wayland", "%F"])

    def test_wayland_flag_not_duplicated(self):
        with tempfile.TemporaryDirectory() as root:
            wrapper, _ = self.make_electron_app(root)
            argv = [str(wrapper), "--ozone-platform=x11"]
            self.assertEqual(self.mod.with_wayland_flag(argv), argv)

    def test_wayland_flag_skipped_for_native_apps(self):
        with tempfile.TemporaryDirectory() as root:
            native = Path(root) / "native"
            native.write_text("#!/bin/sh\n")
            native.chmod(native.stat().st_mode | stat.S_IXUSR)
            self.assertEqual(self.mod.with_wayland_flag([str(native)]), [str(native)])

    def test_wayland_flag_goes_after_env_prefix(self):
        with tempfile.TemporaryDirectory() as root:
            wrapper, _ = self.make_electron_app(root)
            argv = self.mod.with_wayland_flag(["env", "A=1", str(wrapper)])
            self.assertEqual(argv, ["env", "A=1", str(wrapper), "--ozone-platform=wayland"])

    def test_normalize_name(self):
        self.assertEqual(self.mod.normalize_name("Antigravity IDE"), "antigravityide")

    def test_loose_match_finds_display_name_class(self):
        app = self.mod.DesktopApp("antigravity-ide", None, "Antigravity IDE", "", "/usr/bin/antigravity-ide", False, "")
        clients = [{"class": "Antigravity IDE", "initialClass": "Antigravity IDE", "pid": 0, "mapped": True, "focusHistoryID": 1}]
        found = self.mod.find_matching_clients(clients, app, {"antigravity-ide"}, "", "antigravity-ide", None)
        self.assertEqual(found, clients)

    def test_loose_match_never_applies_to_shared_browsers(self):
        app = self.mod.DesktopApp("google-chrome", None, "Google Chrome", "", "/opt/google/chrome/google-chrome", False, "")
        clients = [{"class": "Google-Chrome-Beta", "initialClass": "Google-Chrome-Beta", "pid": 0, "mapped": True}]
        found = self.mod.find_matching_clients(clients, app, {"google-chrome"}, "", "google-chrome", None)
        self.assertEqual(found, [])


if __name__ == "__main__":
    unittest.main()

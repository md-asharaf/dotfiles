#!/usr/bin/env python3
"""Fast persistent search & execution backend for Quickshell macOS Spotlight."""

from __future__ import annotations

import configparser
import datetime
import glob
import json
import os
import re
import shlex
import shutil
import socket
import sqlite3
import subprocess
import sys
import tempfile
import urllib.parse
from pathlib import Path
from typing import Any
from xml.etree import ElementTree

import extras
import widgets_backend

HOME = Path.home()
XDG_DATA_HOME = Path(os.environ.get("XDG_DATA_HOME", HOME / ".local/share"))
XDG_STATE_HOME = Path(os.environ.get("XDG_STATE_HOME", HOME / ".local/state"))
XDG_CONFIG_HOME = Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config"))
XDG_RUNTIME_DIR = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"))

APP_DIRS = [
    XDG_DATA_HOME / "applications",
    Path("/usr/local/share/applications"),
    Path("/usr/share/applications"),
]
APPS_DB = XDG_STATE_HOME / "caelestia" / "apps.sqlite"
CLI_JSON = XDG_CONFIG_HOME / "caelestia" / "cli.json"
DESKTOP_FOCUS_LAUNCH = HOME / ".local/bin" / "desktop-focus-launch"

FILE_ROOTS = [
    HOME / "Desktop",
    HOME / "Documents",
    HOME / "Downloads",
    HOME / "Pictures",
    HOME / "Videos",
    HOME / "coding",
]
IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp", ".svg"}

CLASS_ALIASES: dict[str, set[str]] = {
    "antigravity-ide": {"antigravity-ide"},
    "chrome-agimnkijcaahngcdmfeangaknmldooml-default": {
        "crx_agimnkijcaahngcdmfeangaknmldooml",
        "chrome-agimnkijcaahngcdmfeangaknmldooml-default",
    },
    "com.mitchellh.ghostty": {"com.mitchellh.ghostty", "ghostty"},
    "dev.zed.zed": {"dev.zed.zed", "zed", "zeditor"},
    "google-chrome": {"google-chrome", "google-chrome-stable"},
    "org.gnome.nautilus": {"org.gnome.nautilus", "nautilus"},
    "org.telegram.desktop": {"org.telegram.desktop", "telegramdesktop"},
    "postman": {"postman"},
    "spotify": {"spotify"},
    "termius": {"termius"},
    "vesktop": {"vesktop", "discord"},
    "whatsapp-linux-desktop": {"whatsapp desktop", "whatsapp-linux-desktop"},
    "zen": {"zen", "zen-browser", "zen-beta"},
}

SYSTEM_ACTIONS = [
    {
        "id": "sys_lock",
        "title": "Lock Screen",
        "subtitle": "Lock current session",
        "keywords": "lock screen sleep",
        "icon": "system-lock-screen",
        "cmd": ["caelestia", "shell", "lock", "lock"],
        "altCmd": ["loginctl", "lock-session"],
    },
    {
        "id": "sys_sleep",
        "title": "Sleep",
        "subtitle": "Suspend computer to RAM",
        "keywords": "sleep suspend",
        "icon": "system-suspend",
        "cmd": ["systemctl", "suspend-then-hibernate"],
    },
    {
        "id": "sys_restart",
        "title": "Restart",
        "subtitle": "Reboot computer",
        "keywords": "restart reboot",
        "icon": "system-reboot",
        "cmd": ["systemctl", "reboot"],
    },
    {
        "id": "sys_shutdown",
        "title": "Shut Down",
        "subtitle": "Power off computer",
        "keywords": "shutdown poweroff power off",
        "icon": "system-shutdown",
        "cmd": ["systemctl", "poweroff"],
    },
    {
        "id": "sys_logout",
        "title": "Log Out",
        "subtitle": "Exit Hyprland session",
        "keywords": "logout log out exit",
        "icon": "system-log-out",
        "cmd": ["uwsm", "stop"],
    },
    {
        "id": "sys_reload_hypr",
        "title": "Reload Hyprland",
        "subtitle": "Reload window manager configuration",
        "keywords": "reload hyprland config",
        "icon": "preferences-desktop",
        "cmd": ["hyprctl", "reload", "config-only"],
    },
    {
        "id": "ui_control_center",
        "title": "Control Center",
        "subtitle": "Wi-Fi, Bluetooth, Audio, Brightness & Power",
        "keywords": "control center wifi bluetooth brightness volume dnd caffeine quick settings",
        "icon": "preferences-system",
        "cmd": ["qs", "ipc", "-p", str(HOME / ".config/spotlight"), "call", "control", "toggle"],
    },
    {
        "id": "ui_screenshot_ocr",
        "title": "Screenshot & OCR Toolbar",
        "subtitle": "Capture region, window, annotate or copy screen text",
        "keywords": "screenshot capture snip ocr text picker grim slurp",
        "icon": "applets-screenshooter",
        "cmd": ["qs", "ipc", "-p", str(HOME / ".config/spotlight"), "call", "capture", "openBar"],
    },
    {
        "id": "ui_desktop_widgets",
        "title": "Toggle Desktop Widgets",
        "subtitle": "Show or hide weather, stats, clocks & To-Do cards",
        "keywords": "widgets desktop cards weather clocks todo system stats",
        "icon": "preferences-desktop-wallpaper",
        "cmd": ["qs", "ipc", "-p", str(HOME / ".config/spotlight"), "call", "widgets", "toggle"],
    },
    {
        "id": "ui_clipboard_mgr",
        "title": "Clipboard History",
        "subtitle": "Browse copied text and image previews",
        "keywords": "clipboard history paste cliphist",
        "icon": "edit-paste",
        "cmd": ["qs", "ipc", "-p", str(HOME / ".config/spotlight"), "call", "clipboard", "toggle"],
    },
]


def find_hypr_socket() -> Path | None:
    sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")
    if sig:
        p = XDG_RUNTIME_DIR / "hypr" / sig / ".socket.sock"
        if p.exists():
            return p
    socks = sorted(
        glob.glob(str(XDG_RUNTIME_DIR / "hypr" / "*" / ".socket.sock")),
        key=lambda s: os.path.getmtime(s),
        reverse=True,
    )
    return Path(socks[0]) if socks else None


def hypr_query(msg: str, is_json: bool = True) -> Any:
    sock_path = find_hypr_socket()
    if not sock_path:
        return [] if is_json else ""
    wire = f"j/{msg}" if is_json else msg
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
        sock.connect(str(sock_path))
        sock.sendall(wire.encode())
        chunks = []
        while True:
            chunk = sock.recv(8192)
            if not chunk:
                break
            chunks.append(chunk)
    resp = b"".join(chunks).decode(errors="replace")
    return json.loads(resp) if is_json else resp


def focus_hypr_window(address: str, ws_name: str) -> None:
    try:
        st = hypr_query("status", is_json=True)
        is_lua = isinstance(st, dict) and st.get("configProvider") == "lua"
    except Exception:
        is_lua = False

    try:
        mons = hypr_query("monitors", is_json=True)
        focused = next((m for m in mons if m.get("focused")), mons[0] if mons else None)
        active_sp = str((focused.get("specialWorkspace") or {}).get("name", "") or "") if focused else ""
    except Exception:
        active_sp = ""

    if ws_name.startswith("special:"):
        if active_sp != ws_name:
            if is_lua:
                hypr_query(f'dispatch hl.dsp.focus({{ workspace = "{ws_name}" }})', is_json=False)
            else:
                hypr_query(f"dispatch togglespecialworkspace {ws_name.split(':', 1)[1]}", is_json=False)
    elif active_sp.startswith("special:"):
        sp = active_sp.split(":", 1)[1]
        if is_lua:
            hypr_query(f'dispatch hl.dsp.workspace.toggle_special("{sp}")', is_json=False)
        else:
            hypr_query(f"dispatch togglespecialworkspace {sp}", is_json=False)

    if is_lua:
        hypr_query(f'dispatch hl.dsp.focus({{ window = "address:{address}" }})', is_json=False)
    else:
        hypr_query(f"dispatch focuswindow address:{address}", is_json=False)


def close_hypr_window(address: str) -> None:
    try:
        st = hypr_query("status", is_json=True)
        is_lua = isinstance(st, dict) and st.get("configProvider") == "lua"
    except Exception:
        is_lua = False
    if is_lua:
        hypr_query(f'dispatch hl.dsp.window.close({{ window = "address:{address}" }})', is_json=False)
    else:
        hypr_query(f"dispatch closewindow address:{address}", is_json=False)


def human_size(size: int) -> str:
    val = float(size)
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if val < 1024 or unit == "TB":
            return f"{int(val)} {unit}" if unit == "B" else f"{val:.1f} {unit}"
        val /= 1024.0
    return f"{size} B"


def human_mtime(ts: float) -> str:
    dt = datetime.datetime.fromtimestamp(ts)
    today = datetime.date.today()
    if dt.date() == today:
        return dt.strftime("Today, %H:%M")
    if dt.date() == today - datetime.timedelta(days=1):
        return dt.strftime("Yesterday, %H:%M")
    return dt.strftime("%b %d, %Y %H:%M")


def score_match(query: str, text: str, extra: str = "") -> float:
    q = query.strip().lower()
    if not q:
        return 0.0
    t = text.lower()
    e = extra.lower()

    if t == q:
        return 100.0
    if t.startswith(q):
        return 90.0 - min(len(t) - len(q), 30) * 0.2
    words = re.split(r"[\s._-]+", t)
    if any(w.startswith(q) for w in words if w):
        return 76.0
    if q in t:
        return 68.0 - t.index(q) * 0.15

    # Subsequence fuzzy match on title
    qi = 0
    for ch in t:
        if qi < len(q) and ch == q[qi]:
            qi += 1
    if qi == len(q) and len(q) >= 2:
        return 52.0 - min(len(t) - len(q), 40) * 0.25

    if e and q in e:
        return 42.0
    return 0.0


class SpotlightBackend:
    def __init__(self) -> None:
        self.apps: list[dict[str, Any]] = []
        self.class_to_app: dict[str, dict[str, Any]] = {}
        self.scratchpad_classes: dict[str, str] = {}
        self.app_freq: dict[str, int] = {}
        self.zen_profile: Path | None = self._find_zen_profile()
        self.zen_bookmarks: list[dict[str, Any]] = []
        self.zen_mtime: float = 0.0
        self.jetbrains_projects: list[dict[str, Any]] = []
        self.git_repos: list[dict[str, Any]] = []
        self.clients_cache: list[dict[str, Any]] = []
        self.reload_all()

    def reload_all(self) -> None:
        self._load_scratchpads()
        self._load_app_freq()
        self._load_apps()
        self._load_jetbrains_projects()
        self.git_repos = extras.load_git_repos(HOME / "coding")
        self._refresh_clients()
        self._maybe_reload_zen()

    def _load_scratchpads(self) -> None:
        self.scratchpad_classes = {}
        if not CLI_JSON.is_file():
            return
        try:
            toggles = json.loads(CLI_JSON.read_text(encoding="utf-8")).get("toggles", {})
            for sp_name, entries in toggles.items():
                if not isinstance(entries, dict):
                    continue
                for cfg in entries.values():
                    if not isinstance(cfg, dict) or not cfg.get("enable"):
                        continue
                    for rule in cfg.get("match") or []:
                        cls = str(rule.get("class", "")).strip().lower()
                        if cls:
                            self.scratchpad_classes[cls] = sp_name
        except Exception:
            pass

    def _load_app_freq(self) -> None:
        self.app_freq = {}
        if not APPS_DB.is_file():
            return
        try:
            conn = sqlite3.connect(f"file:{APPS_DB}?mode=ro", uri=True)
            for row in conn.execute("SELECT id, frequency FROM frequencies"):
                self.app_freq[str(row[0]).lower()] = int(row[1])
            conn.close()
        except Exception:
            pass

    def _load_apps(self) -> None:
        seen_ids: set[str] = set()
        apps: list[dict[str, Any]] = []
        c2a: dict[str, dict[str, Any]] = {}

        for d in APP_DIRS:
            if not d.is_dir():
                continue
            for p in sorted(d.glob("*.desktop")):
                if p.name in seen_ids:
                    continue
                seen_ids.add(p.name)
                cp = configparser.ConfigParser(interpolation=None, strict=False)
                try:
                    cp.read(p, encoding="utf-8")
                    if "Desktop Entry" not in cp:
                        continue
                    e = cp["Desktop Entry"]
                    if e.get("Type", "") != "Application":
                        continue
                    if e.getboolean("NoDisplay", False) or e.getboolean("Hidden", False):
                        continue
                    name = e.get("Name", "").strip()
                    if not name:
                        continue
                    did = p.stem
                    wm_class = e.get("StartupWMClass", "").strip().lower()
                    icon = e.get("Icon", "application-x-executable").strip()
                    comment = (e.get("Comment", "") or e.get("GenericName", "")).strip()
                    keywords = e.get("Keywords", "").strip()
                    categories = e.get("Categories", "").strip()
                    raw_exec = (e.get("X-Original-Exec", "") or e.get("Exec", "")).strip()
                    if not raw_exec:
                        continue

                    cand_classes = set(CLASS_ALIASES.get(did.lower(), set()))
                    if wm_class:
                        cand_classes.add(wm_class)
                    cand_classes.add(did.lower())
                    if "." in did:
                        cand_classes.add(did.lower().split(".")[-1])

                    app_obj = {
                        "desktop_file": p.name,
                        "desktop_id": did,
                        "name": name,
                        "icon": icon,
                        "comment": comment or "Application",
                        "keywords": f"{keywords} {categories} {did}",
                        "classes": cand_classes,
                        "freq": self.app_freq.get(did.lower(), 0),
                    }
                    apps.append(app_obj)
                    for ck in cand_classes:
                        c2a.setdefault(ck, app_obj)
                except Exception:
                    continue

        self.apps = apps
        self.class_to_app = c2a

    def _find_zen_profile(self) -> Path | None:
        zen_root = XDG_CONFIG_HOME / "zen"
        if not zen_root.is_dir():
            return None
        ini = zen_root / "profiles.ini"
        candidates: list[Path] = []
        if ini.is_file():
            cp = configparser.ConfigParser()
            cp.read(ini, encoding="utf-8")
            for sec in cp.sections():
                if sec.startswith("Install") and "Default" in cp[sec]:
                    candidates.append(zen_root / cp[sec]["Default"])
            for sec in cp.sections():
                if sec.startswith("Profile") and "Path" in cp[sec]:
                    candidates.append(zen_root / cp[sec]["Path"])
        for c in candidates:
            if (c / "places.sqlite").is_file():
                return c
        return None

    def _maybe_reload_zen(self) -> None:
        if not self.zen_profile:
            return
        db = self.zen_profile / "places.sqlite"
        if not db.is_file():
            return
        mtime = db.stat().st_mtime
        if mtime == self.zen_mtime and self.zen_bookmarks:
            return
        self.zen_mtime = mtime
        tmp = tempfile.mkdtemp(prefix="spotlight_zen_")
        try:
            for suf in ("", "-wal", "-shm"):
                src = db.parent / f"{db.name}{suf}"
                if src.exists():
                    shutil.copy2(src, Path(tmp) / src.name)
            conn = sqlite3.connect(Path(tmp) / db.name)
            rows = conn.execute("""
                SELECT COALESCE(b.title, p.title, p.url), p.url
                FROM moz_bookmarks b
                JOIN moz_places p ON p.id = b.fk
                WHERE b.type = 1 AND p.hidden = 0 AND p.url IS NOT NULL AND p.url NOT LIKE 'place:%'
            """).fetchall()
            conn.close()
            self.zen_bookmarks = [
                {"title": (t or u).strip(), "url": u} for t, u in rows if u
            ]
        except Exception:
            pass
        finally:
            shutil.rmtree(tmp, ignore_errors=True)

    def _query_zen_history(self, q: str, limit: int = 12) -> list[dict[str, Any]]:
        if not self.zen_profile:
            return []
        db = self.zen_profile / "places.sqlite"
        if not db.is_file():
            return []
        tmp = tempfile.mkdtemp(prefix="spotlight_zen_h_")
        try:
            for suf in ("", "-wal", "-shm"):
                src = db.parent / f"{db.name}{suf}"
                if src.exists():
                    shutil.copy2(src, Path(tmp) / src.name)
            conn = sqlite3.connect(Path(tmp) / db.name)
            rows = conn.execute(
                """
                SELECT COALESCE(p.title, p.url), p.url
                FROM moz_places p
                WHERE p.hidden = 0
                  AND p.url IS NOT NULL
                  AND p.last_visit_date IS NOT NULL
                  AND p.url NOT LIKE 'place:%'
                  AND (p.title LIKE ? OR p.url LIKE ?)
                ORDER BY p.last_visit_date DESC
                LIMIT ?
                """,
                (f"%{q}%", f"%{q}%", limit),
            ).fetchall()
            conn.close()
            return [{"title": (t or u).strip(), "url": u} for t, u in rows if u]
        except Exception:
            return []
        finally:
            shutil.rmtree(tmp, ignore_errors=True)

    def _load_jetbrains_projects(self) -> None:
        ides = [
            ("DataGrip", "jetbrains-datagrip", "JetBrains/DataGrip", "datagrip"),
            ("IntelliJ IDEA", "jetbrains-idea", "JetBrains/IntelliJIdea", "idea"),
            ("PyCharm", "jetbrains-pycharm", "JetBrains/PyCharm", "pycharm"),
            ("WebStorm", "jetbrains-webstorm", "JetBrains/WebStorm", "webstorm"),
        ]
        projects: list[dict[str, Any]] = []
        for ide_name, icon, cfg_prefix, bin_name in ides:
            exe = shutil.which(bin_name)
            if not exe:
                continue
            dirs = sorted(XDG_CONFIG_HOME.glob(f"{cfg_prefix}*"))
            if not dirs:
                continue
            xml_path = dirs[-1] / "options" / "recentProjects.xml"
            if not xml_path.is_file():
                continue
            try:
                root = ElementTree.parse(xml_path).getroot()
                for entry in root.findall(".//component[@name='RecentProjectsManager']//entry[@key]"):
                    raw_path = entry.attrib["key"].replace("$USER_HOME$", str(HOME))
                    if not os.path.exists(raw_path):
                        continue
                    ts_el = entry.find(".//option[@name='projectOpenTimestamp']")
                    ts = int(ts_el.attrib.get("value", "0")) if ts_el is not None else 0
                    projects.append({
                        "name": Path(raw_path).name,
                        "path": raw_path,
                        "ide": ide_name,
                        "icon": icon,
                        "bin": exe,
                        "ts": ts,
                    })
            except Exception:
                continue
        projects.sort(key=lambda p: p["ts"], reverse=True)
        self.jetbrains_projects = projects

    def _refresh_clients(self) -> None:
        try:
            raw = hypr_query("clients", is_json=True)
            self.clients_cache = [c for c in raw if isinstance(c, dict) and c.get("mapped", True)]
        except Exception:
            self.clients_cache = []

    def _eval_calc(self, query: str) -> dict[str, Any] | None:
        q = query.strip()
        if len(q) < 2:
            return None
        looks_calc = bool(
            re.search(r"[\d)]\s*([+\-*/^%]|\b(in|to|of)\b)", q, re.I)
            or re.match(r"^(0x[0-9a-f]+|0b[01]+|\d+(\.\d+)?\s*[a-zA-Z°]+)", q, re.I)
            or re.match(r"^(sin|cos|tan|sqrt|log|ln|abs)\s*\(", q, re.I)
        )
        if not looks_calc or not shutil.which("qalc"):
            return None
        qalc_expr = re.sub(r"\s+in\s+(?=[A-Za-z°])", " to ", q, flags=re.I)
        qalc_expr = re.sub(
            r"(\d(?:\.\d+)?)\s*°?([cf])\s+to\s+°?([cfk])\b",
            lambda m: f"{m.group(1)} °{m.group(2).upper()} to °{m.group(3).upper()}",
            qalc_expr,
            flags=re.I,
        )
        try:
            proc = subprocess.run(["qalc", "-t", qalc_expr], capture_output=True, text=True, timeout=0.6)
            ans = proc.stdout.strip()
            if not ans or "error" in ans.lower() or "warning" in ans.lower() or ans == q:
                return None
            return {
                "id": f"calc_{q}",
                "category": "Calculator",
                "title": ans,
                "subtitle": f"= {q}",
                "icon": "accessories-calculator",
                "isCalc": True,
                "action": "copy_text",
                "copyText": ans,
                "score": 110.0,
                "preview": {
                    "kind": "Calculator",
                    "headline": ans,
                    "subheadline": q,
                    "meta": [
                        {"label": "Expression", "value": q},
                        {"label": "Result", "value": ans},
                    ],
                    "primaryLabel": "Copy Result",
                    "secondaryLabel": "Copy Expression",
                    "secondaryAction": "copy_expr",
                },
            }
        except Exception:
            return None

    def _search_files(self, query: str, limit: int = 16) -> list[dict[str, Any]]:
        q = query.strip()
        if q.startswith("~/") or q.startswith("/"):
            return self._browse_path(q, limit)
        roots = [str(r) for r in FILE_ROOTS if r.is_dir()]
        if not roots or not shutil.which("fd"):
            return []
        cmd = [
            "fd",
            "--fixed-strings",
            "--ignore-case",
            "--max-depth",
            "5",
            "--max-results",
            str(limit),
            "--exclude",
            ".git",
            "--exclude",
            "node_modules",
            "--exclude",
            "__pycache__",
            "--exclude",
            ".venv",
            q,
            *roots,
        ]
        try:
            proc = subprocess.run(cmd, capture_output=True, text=True, timeout=0.8)
        except Exception:
            return []

        items: list[dict[str, Any]] = []
        home_str = str(HOME)
        for line in proc.stdout.splitlines():
            p_str = line.rstrip("/")
            if not p_str:
                continue
            p = Path(p_str)
            is_dir = p.is_dir()
            try:
                st = p.stat()
                size_str = "Folder" if is_dir else human_size(st.st_size)
                mod_str = human_mtime(st.st_mtime)
            except Exception:
                size_str = ""
                mod_str = ""

            ext = p.suffix.lower()
            is_img = (not is_dir) and (ext in IMAGE_EXTS)
            parent = str(p.parent)
            pretty_parent = parent.replace(home_str, "~", 1) if parent.startswith(home_str) else parent
            sc = score_match(q, p.name, pretty_parent) * 0.85
            if sc <= 0:
                sc = 45.0

            icon = str(p) if is_img else ("folder" if is_dir else self._mime_icon(ext))
            items.append({
                "id": f"file_{p_str}",
                "category": "Folders" if is_dir else "Files",
                "title": p.name,
                "subtitle": pretty_parent,
                "icon": icon,
                "isImage": is_img,
                "action": "open_file",
                "path": p_str,
                "isDir": is_dir,
                "score": sc,
                "preview": {
                    "kind": "Folder" if is_dir else (f"{ext[1:].upper()} File" if ext else "File"),
                    "imagePath": p_str if is_img else "",
                    "meta": [
                        {"label": "Location", "value": pretty_parent},
                        {"label": "Size", "value": size_str},
                        {"label": "Modified", "value": mod_str},
                    ],
                    "primaryLabel": "Open Folder" if is_dir else "Open",
                    "secondaryLabel": "Reveal in Files",
                    "secondaryAction": "reveal_file",
                },
            })
        return items

    def _browse_path(self, raw: str, limit: int = 16) -> list[dict[str, Any]]:
        expanded = os.path.expanduser(raw)
        p = Path(expanded)
        if p.is_dir() and raw.endswith("/"):
            base_dir, prefix = p, ""
        else:
            base_dir, prefix = p.parent, p.name.lower()
        if not base_dir.is_dir():
            return []
        items: list[dict[str, Any]] = []
        try:
            entries = sorted(base_dir.iterdir(), key=lambda x: (not x.is_dir(), x.name.lower()))
        except Exception:
            return []
        for entry in entries:
            if prefix and not entry.name.lower().startswith(prefix):
                continue
            if not prefix and entry.name.startswith("."):
                continue
            is_dir = entry.is_dir()
            ext = entry.suffix.lower()
            is_img = (not is_dir) and (ext in IMAGE_EXTS)
            p_str = str(entry)
            pretty_parent = str(base_dir).replace(str(HOME), "~", 1)
            items.append({
                "id": f"path_{p_str}",
                "category": "Folders" if is_dir else "Files",
                "title": entry.name,
                "subtitle": pretty_parent,
                "icon": p_str if is_img else ("folder" if is_dir else self._mime_icon(ext)),
                "isImage": is_img,
                "action": "open_file",
                "path": p_str,
                "isDir": is_dir,
                "score": 85.0 if is_dir else 80.0,
                "preview": {
                    "kind": "Folder" if is_dir else "File",
                    "imagePath": p_str if is_img else "",
                    "meta": [{"label": "Path", "value": p_str.replace(str(HOME), "~", 1)}],
                    "primaryLabel": "Open",
                    "secondaryLabel": "Reveal in Files",
                    "secondaryAction": "reveal_file",
                },
            })
            if len(items) >= limit:
                break
        return items

    @staticmethod
    def _mime_icon(ext: str) -> str:
        if ext == ".pdf":
            return "application-pdf"
        if ext in {".zip", ".tar", ".gz", ".xz", ".7z", ".rar"}:
            return "package-x-generic"
        if ext in {".mp4", ".mkv", ".webm", ".mov"}:
            return "video-x-generic"
        if ext in {".mp3", ".flac", ".ogg", ".wav"}:
            return "audio-x-generic"
        if ext in {".py", ".js", ".ts", ".tsx", ".lua", ".qml", ".rs", ".go", ".json", ".md", ".sh"}:
            return "text-x-script"
        return "text-x-generic"

    def query(self, raw_q: str) -> list[dict[str, Any]]:
        q_l = raw_q.lstrip()
        q = q_l.strip()
        if not q:
            return []

        results: list[dict[str, Any]] = []

        # Emoji quick trigger (":rocket", "e fire", "emoji check")
        if q_l.startswith(":"):
            return extras.search_emojis(q_l[1:], limit=18)
        for trig in ("e ", "emoji "):
            if q_l.lower().startswith(trig):
                return extras.search_emojis(q_l[len(trig) :], limit=18)

        # Prefix trigger handling (keep trailing space on triggers like "w ", "f ")
        mode = "all"
        sub_q = q
        for trig, m in (
            ("w ", "windows"),
            ("f ", "files"),
            ("zb ", "bookmarks"),
            ("zh ", "history"),
            ("p ", "projects"),
            ("repo ", "repos"),
            ("git ", "repos"),
            ("cb ", "clipboard"),
            ("clip ", "clipboard"),
        ):
            if q_l.lower().startswith(trig):
                mode = m
                sub_q = q_l[len(trig) :].strip()
                break

        if mode == "clipboard":
            clip_items = extras.list_clipboard(sub_q, limit=20)
            clip_results: list[dict[str, Any]] = []
            for idx, entry in enumerate(clip_items):
                clip_results.append({
                    "id": f"clip_{entry['clipId']}",
                    "category": "Clipboard",
                    "title": entry["title"],
                    "subtitle": f"{entry['kind']} • {entry['metaText']}",
                    "icon": entry["imagePath"] if entry["imagePath"] else "edit-paste",
                    "isImage": bool(entry["imagePath"]),
                    "action": "copy_clip",
                    "clipId": entry["clipId"],
                    "rawSnippet": entry["rawSnippet"],
                    "score": 100.0 - idx * 0.2,
                    "preview": {
                        "kind": f"Clipboard • {entry['kind']}",
                        "imagePath": entry["imagePath"],
                        "meta": [
                            {"label": "Type", "value": entry["kind"]},
                            {"label": "Size", "value": entry["metaText"]},
                        ],
                        "primaryLabel": "Copy to Clipboard",
                        "secondaryLabel": "Delete Entry",
                        "secondaryAction": "delete_clip",
                    },
                })
            return clip_results

        web_prefixes = {
            "g ": ("Google Search", "google-chrome", "https://www.google.com/search?q="),
            "yt ": ("YouTube Search", "youtube", "https://www.youtube.com/results?search_query="),
            "gh ": ("GitHub Search", "github", "https://github.com/search?q="),
            "aw ": ("Arch Wiki", "archlinux-logo", "https://wiki.archlinux.org/index.php?search="),
        }
        for trig, (label, ic, base_url) in web_prefixes.items():
            if q_l.lower().startswith(trig):
                term = q_l[len(trig) :].strip()
                url = base_url + urllib.parse.quote(term)
                return [{
                    "id": f"web_{trig}_{term}",
                    "category": "Web Search",
                    "title": f"{label}: {term}" if term else label,
                    "subtitle": url,
                    "icon": ic,
                    "action": "open_url",
                    "url": url,
                    "score": 100.0,
                    "preview": {
                        "kind": "Web Search",
                        "meta": [{"label": "Engine", "value": label}, {"label": "Query", "value": term or "(empty)"}],
                        "primaryLabel": "Search in Zen Browser",
                        "secondaryLabel": "Copy URL",
                        "secondaryAction": "copy_url",
                    },
                }]

        if q.startswith("~/") or q.startswith("/"):
            return self._browse_path(q, limit=20)

        # 1. Calculator & Quick Timers / Media
        if mode == "all":
            calc = self._eval_calc(q)
            if calc:
                results.append(calc)
            results.extend(extras.query_timers(q))
            results.extend(extras.match_media_actions(sub_q))

        # 2. Applications
        if mode == "all":
            running_by_class: dict[str, dict[str, Any]] = {}
            for c in self.clients_cache:
                cls = str(c.get("class", "")).strip().lower()
                if cls:
                    running_by_class.setdefault(cls, c)

            for app in self.apps:
                sc = score_match(sub_q, app["name"], app["keywords"])
                if sc <= 0:
                    continue
                matched_client = None
                for ck in app["classes"]:
                    if ck in running_by_class:
                        matched_client = running_by_class[ck]
                        break
                freq_boost = min(app["freq"] * 0.08, 8.0)
                is_scratch = any(ck in self.scratchpad_classes for ck in app["classes"])
                if matched_client:
                    ws = str((matched_client.get("workspace") or {}).get("name", ""))
                    ws_txt = ws.replace("special:scratch-", "Scratchpad: ").replace("special:", "Special: ")
                    if ws_txt.isdigit():
                        ws_txt = f"Workspace {ws_txt}"
                    status_txt = f"Running • {ws_txt}" if ws_txt else "Running"
                    action_lbl = "Toggle Scratchpad" if is_scratch else "Focus Window"
                else:
                    status_txt = "Scratchpad" if is_scratch else "Not running"
                    action_lbl = "Launch"

                results.append({
                    "id": f"app_{app['desktop_file']}",
                    "category": "Applications",
                    "title": app["name"],
                    "subtitle": status_txt if matched_client else app["comment"],
                    "icon": app["icon"],
                    "action": "launch_desktop",
                    "desktopFile": app["desktop_file"],
                    "score": sc + freq_boost + (4.0 if matched_client else 0.0),
                    "preview": {
                        "kind": "Application",
                        "meta": [
                            {"label": "Status", "value": status_txt},
                            {"label": "Description", "value": app["comment"]},
                            {"label": "Desktop ID", "value": app["desktop_id"]},
                        ],
                        "primaryLabel": action_lbl,
                        "secondaryLabel": "",
                        "secondaryAction": "",
                    },
                })

        # 3. Open Windows
        if mode in ("all", "windows"):
            for c in self.clients_cache:
                cls = str(c.get("class", "")).strip()
                title = str(c.get("title", "")).strip()
                addr = str(c.get("address", "")).strip()
                if not addr or not title or cls.lower() in {"albert", "quickshell"}:
                    continue
                app_meta = self.class_to_app.get(cls.lower())
                app_name = app_meta["name"] if app_meta else cls.split(".")[-1].capitalize()
                icon = app_meta["icon"] if app_meta else cls.lower()
                ws = str((c.get("workspace") or {}).get("name", ""))
                ws_txt = ws.replace("special:scratch-", "Scratchpad: ").replace("special:", "Special: ")
                if ws_txt.isdigit():
                    ws_txt = f"Workspace {ws_txt}"

                if mode == "windows" and not sub_q:
                    sc = 80.0
                else:
                    sc = score_match(sub_q, f"{app_name} — {title}", cls) * (1.0 if mode == "windows" else 0.82)
                if sc <= 0:
                    continue

                results.append({
                    "id": f"win_{addr}",
                    "category": "Windows",
                    "title": f"{app_name} — {title}" if title.lower() != app_name.lower() else app_name,
                    "subtitle": ws_txt or "Open window",
                    "icon": icon,
                    "action": "focus_window",
                    "address": addr,
                    "workspace": ws,
                    "score": sc,
                    "preview": {
                        "kind": "Open Window",
                        "meta": [
                            {"label": "Application", "value": app_name},
                            {"label": "Location", "value": ws_txt or "Active"},
                            {"label": "Class", "value": cls},
                        ],
                        "primaryLabel": "Switch to Window",
                        "secondaryLabel": "Close Window",
                        "secondaryAction": "close_window",
                    },
                })

        # 4. JetBrains Recent Projects
        if mode in ("all", "projects"):
            for proj in self.jetbrains_projects:
                sc = 75.0 if (mode == "projects" and not sub_q) else score_match(sub_q, proj["name"], proj["ide"]) * 0.88
                if sc <= 0:
                    continue
                pretty_path = proj["path"].replace(str(HOME), "~", 1)
                results.append({
                    "id": f"jb_{proj['ide']}_{proj['path']}",
                    "category": "Projects",
                    "title": proj["name"],
                    "subtitle": f"{proj['ide']} • {pretty_path}",
                    "icon": proj["icon"],
                    "action": "open_jetbrains",
                    "bin": proj["bin"],
                    "path": proj["path"],
                    "score": sc,
                    "preview": {
                        "kind": f"{proj['ide']} Project",
                        "meta": [
                            {"label": "IDE", "value": proj["ide"]},
                            {"label": "Path", "value": pretty_path},
                        ],
                        "primaryLabel": f"Open in {proj['ide']}",
                        "secondaryLabel": "Open in Ghostty",
                        "secondaryAction": "open_term",
                    },
                })

        # 4b. Git Repositories under ~/coding
        if mode in ("all", "projects", "repos"):
            for repo in self.git_repos:
                sc = (
                    82.0
                    if (mode == "repos" and not sub_q)
                    else score_match(sub_q, repo["name"], f"{repo['parent']} {repo['branch']} repo git") * (1.0 if mode == "repos" else 0.90)
                )
                if sc <= 0:
                    continue
                results.append({
                    "id": f"repo_{repo['path']}",
                    "category": "Repositories",
                    "title": repo["name"],
                    "subtitle": f"git:{repo['branch']} • {repo['prettyPath']}",
                    "icon": "antigravity-ide",
                    "action": "open_antigravity",
                    "path": repo["path"],
                    "score": sc,
                    "preview": {
                        "kind": "Git Repository",
                        "meta": [
                            {"label": "Branch", "value": repo["branch"]},
                            {"label": "Folder", "value": repo["parent"]},
                            {"label": "Path", "value": repo["prettyPath"]},
                        ],
                        "primaryLabel": "Open in Antigravity",
                        "secondaryLabel": "Open in Zed",
                        "secondaryAction": "open_zed",
                    },
                })

        # 5. Zen Bookmarks & History
        if mode in ("all", "bookmarks"):
            for bm in self.zen_bookmarks:
                sc = 70.0 if (mode == "bookmarks" and not sub_q) else score_match(sub_q, bm["title"], bm["url"]) * 0.72
                if sc <= 0:
                    continue
                results.append({
                    "id": f"zb_{bm['url']}",
                    "category": "Bookmarks",
                    "title": bm["title"],
                    "subtitle": bm["url"],
                    "icon": "zen-browser",
                    "action": "open_url",
                    "url": bm["url"],
                    "score": sc,
                    "preview": {
                        "kind": "Zen Bookmark",
                        "meta": [{"label": "URL", "value": bm["url"]}],
                        "primaryLabel": "Open in Zen",
                        "secondaryLabel": "Copy URL",
                        "secondaryAction": "copy_url",
                    },
                })
        if mode == "history":
            for h in self._query_zen_history(sub_q, limit=16):
                results.append({
                    "id": f"zh_{h['url']}",
                    "category": "History",
                    "title": h["title"],
                    "subtitle": h["url"],
                    "icon": "zen-browser",
                    "action": "open_url",
                    "url": h["url"],
                    "score": 70.0,
                    "preview": {
                        "kind": "Zen History",
                        "meta": [{"label": "URL", "value": h["url"]}],
                        "primaryLabel": "Open in Zen",
                        "secondaryLabel": "Copy URL",
                        "secondaryAction": "copy_url",
                    },
                })

        # 6. Files & Folders
        if mode == "files" or (mode == "all" and len(sub_q) >= 2):
            if sub_q:
                results.extend(self._search_files(sub_q, limit=18 if mode == "files" else 10))

        # 7. System Actions
        if mode == "all":
            for sa in SYSTEM_ACTIONS:
                sc = score_match(sub_q, sa["title"], sa["keywords"]) * 0.85
                if sc <= 0:
                    continue
                results.append({
                    "id": sa["id"],
                    "category": "System",
                    "title": sa["title"],
                    "subtitle": sa["subtitle"],
                    "icon": sa["icon"],
                    "action": "run_cmd",
                    "cmd": sa["cmd"],
                    "score": sc,
                    "preview": {
                        "kind": "System Action",
                        "meta": [{"label": "Action", "value": sa["subtitle"]}],
                        "primaryLabel": sa["title"],
                        "secondaryLabel": "",
                        "secondaryAction": "",
                    },
                })

        # Sort by score desc and cap cleanly
        results.sort(key=lambda r: r["score"], reverse=True)
        trimmed = results[:18]

        # 8. Web fallback if few/no local results (or always at bottom for non-calc)
        if mode == "all" and len(sub_q) >= 2 and not any(r["category"] == "Calculator" for r in trimmed):
            g_url = "https://www.google.com/search?q=" + urllib.parse.quote(sub_q)
            trimmed.append({
                "id": f"web_fallback_{sub_q}",
                "category": "Web Search",
                "title": f'Search Google for "{sub_q}"',
                "subtitle": g_url,
                "icon": "zen-browser",
                "action": "open_url",
                "url": g_url,
                "score": 5.0,
                "preview": {
                    "kind": "Web Search",
                    "meta": [{"label": "Engine", "value": "Google"}, {"label": "Query", "value": sub_q}],
                    "primaryLabel": "Search in Zen Browser",
                    "secondaryLabel": "Copy URL",
                    "secondaryAction": "copy_url",
                },
            })

        return trimmed

    def execute(self, item: dict[str, Any], secondary: bool = False) -> None:
        action = (item.get("preview") or {}).get("secondaryAction", "") if secondary else item.get("action", "")
        if not action:
            action = item.get("action", "")

        if action == "launch_desktop":
            extras.spawn_detached([str(DESKTOP_FOCUS_LAUNCH), item["desktopFile"]])
        elif action == "focus_window":
            focus_hypr_window(item["address"], item.get("workspace", ""))
        elif action == "close_window":
            close_hypr_window(item["address"])
        elif action == "copy_text":
            subprocess.run(["wl-copy"], input=item.get("copyText", ""), text=True)
        elif action == "copy_expr":
            prev = item.get("preview") or {}
            expr = prev.get("exprCopyText") or prev.get("subheadline", "")
            subprocess.run(["wl-copy"], input=expr, text=True)
        elif action == "copy_clip":
            extras.copy_clipboard_id(str(item.get("clipId", "")))
        elif action == "delete_clip":
            extras.delete_clipboard_entry(str(item.get("clipId", "")), str(item.get("rawSnippet", "")))
        elif action == "start_timer":
            extras.start_detached_timer(int(item.get("timerSecs", 300)), str(item.get("timerLabel", "Spotlight Timer")))
        elif action == "cancel_timer":
            extras.cancel_timer(int(item.get("timerPid", 0)))
        elif action == "open_antigravity":
            extras.spawn_detached(["antigravity-ide", item["path"]])
        elif action == "open_zed":
            extras.spawn_detached(["zeditor", item["path"]])
        elif action == "copy_url":
            subprocess.run(["wl-copy"], input=item.get("url", ""), text=True)
        elif action == "open_file":
            extras.spawn_detached(["xdg-open", item["path"]])
        elif action == "reveal_file":
            extras.spawn_detached(["nautilus", "--select", item["path"]])
        elif action == "open_term":
            extras.spawn_detached(["ghostty", "--gtk-single-instance=false"], cwd=item.get("path", str(HOME)))
        elif action == "open_url":
            extras.spawn_detached(["xdg-open", item["url"]])
            # Also focus Zen if already open
            for c in self.clients_cache:
                if "zen" in str(c.get("class", "")).lower():
                    focus_hypr_window(c["address"], str((c.get("workspace") or {}).get("name", "")))
                    break
        elif action == "open_jetbrains":
            extras.spawn_detached([item["bin"], item["path"]])
        elif action == "run_cmd":
            extras.spawn_detached(item["cmd"], isolate_scope=False)


def _start_dbus_notif_watcher(out_lock: "threading.Lock") -> None:
    """Stream org.freedesktop.Notifications.Notify calls via dbus-monitor in real time."""
    import atexit
    import threading
    import subprocess as _sp

    active_proc: list[_sp.Popen[str] | None] = [None]

    def _cleanup() -> None:
        p = active_proc[0]
        if p is not None and p.poll() is None:
            p.terminate()

    atexit.register(_cleanup)

    def _emit(payload: dict) -> None:
        with out_lock:
            print(json.dumps(payload), flush=True)

    def _worker() -> None:
        while True:
            try:
                proc = _sp.Popen(
                    [
                        "stdbuf",
                        "-oL",
                        "dbus-monitor",
                        "--session",
                        "type='method_call',interface='org.freedesktop.Notifications',member='Notify'",
                    ],
                    stdout=_sp.PIPE,
                    stderr=_sp.DEVNULL,
                    text=True,
                    bufsize=1,
                )
                active_proc[0] = proc
            except Exception:
                return
            in_notify = False
            strings: list[str] = []
            want_hint_val = False
            image_path = ""
            in_multiline = False
            cur_str = ""
            for raw in proc.stdout or ():
                line = raw.rstrip("\n")
                if "member=Notify" in line and "method call" in line:
                    in_notify = True
                    strings = []
                    want_hint_val = False
                    image_path = ""
                    in_multiline = False
                    cur_str = ""
                    continue
                if not in_notify:
                    continue
                if in_multiline:
                    if line.endswith('"') and not line.endswith('\\"'):
                        cur_str += " " + line[:-1]
                        strings.append(cur_str.replace('\\"', '"').replace("\\n", " "))
                        in_multiline = False
                        cur_str = ""
                    else:
                        cur_str += " " + line
                    continue
                stripped = line.lstrip()
                if len(strings) < 4:
                    if stripped.startswith('string "'):
                        if stripped.endswith('"') and len(stripped) >= 9 and not stripped.endswith('\\"'):
                            strings.append(stripped[8:-1].replace('\\"', '"').replace("\\n", " "))
                        else:
                            in_multiline = True
                            cur_str = stripped[8:]
                    continue
                if stripped in ('string "image-path"', 'string "image_path"'):
                    want_hint_val = True
                elif want_hint_val and stripped.startswith("variant"):
                    idx = stripped.find('string "')
                    if idx != -1 and stripped.endswith('"'):
                        image_path = stripped[idx + 8 : -1]
                    want_hint_val = False
                elif stripped.startswith("int32 ") or stripped.startswith("method call"):
                    if len(strings) == 4:
                        app_name, app_icon, summary, body = strings
                        item = {
                            "time": datetime.datetime.now(datetime.timezone.utc).isoformat().replace("+00:00", "Z"),
                            "appName": app_name or "System",
                            "appIcon": app_icon.strip(),
                            "image": image_path.strip() or (app_icon.strip() if app_icon.strip().startswith(("/", "file://")) else ""),
                            "summary": summary or "",
                            "body": body or "",
                        }
                        if not widgets_backend._load_dnd():
                            _emit({"type": "notif_toast", "notif": item})
                        widgets_backend.record_dbus_notif(
                            app_name, summary, body, app_icon=app_icon, image_path=image_path
                        )
                    in_notify = False
            proc.wait()

    threading.Thread(target=_worker, daemon=True).start()


def main() -> int:
    import threading

    def _mute_caelestia_async() -> None:
        # Wait briefly on cold boot so caelestia shell is up before muting duplicate popups
        for delay in (0.5, 2.5, 5.0):
            rc, _ = widgets_backend._run_cmd(["caelestia", "shell", "notifs", "enableDnd"], 0.8)
            if rc == 0:
                return
            time.sleep(delay)

    out_lock = threading.Lock()
    threading.Thread(target=_mute_caelestia_async, daemon=True).start()
    _start_dbus_notif_watcher(out_lock)
    backend = SpotlightBackend()
    for raw_line in sys.stdin:
        line = raw_line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except Exception:
            continue

        rtype = req.get("type")
        if rtype == "refresh":
            backend._refresh_clients()
            backend._load_app_freq()
            backend._load_apps()
            backend._maybe_reload_zen()
            print(json.dumps({"type": "refreshed"}), flush=True)
        elif rtype == "query":
            qid = req.get("id", 0)
            q = req.get("q", "")
            results = backend.query(q)
            print(json.dumps({"type": "results", "id": qid, "q": q, "results": results}), flush=True)
        elif rtype == "exec":
            item = req.get("item") or {}
            secondary = bool(req.get("secondary", False))
            backend.execute(item, secondary=secondary)
            print(json.dumps({"type": "executed"}), flush=True)
        elif rtype == "clipboard_list":
            cid_req = req.get("id", 0)
            q = req.get("q", "")
            items = extras.list_clipboard(q, limit=55)
            print(json.dumps({"type": "clipboard_list", "id": cid_req, "q": q, "items": items}), flush=True)
        elif rtype == "clipboard_preview":
            cid = str(req.get("clipId", ""))
            txt = extras.decode_clip_preview(cid)
            print(json.dumps({"type": "clipboard_preview", "clipId": cid, "text": txt}), flush=True)
        elif rtype == "clipboard_exec":
            extras.copy_clipboard_id(str(req.get("clipId", "")))
            print(json.dumps({"type": "clipboard_done"}), flush=True)
        elif rtype == "clipboard_delete":
            extras.delete_clipboard_entry(str(req.get("clipId", "")), str(req.get("rawSnippet", "")))
            items = extras.list_clipboard(req.get("q", ""), limit=55)
            print(json.dumps({"type": "clipboard_list", "id": req.get("id", 0), "q": req.get("q", ""), "items": items}), flush=True)
        elif rtype == "clipboard_wipe":
            extras.wipe_clipboard()
            print(json.dumps({"type": "clipboard_list", "id": req.get("id", 0), "q": "", "items": []}), flush=True)
        elif rtype == "switcher_list":
            backend._refresh_clients()
            items = extras.list_switcher_windows(backend.clients_cache, backend.class_to_app)
            print(json.dumps({"type": "switcher_list", "items": items}), flush=True)
        elif rtype == "switcher_focus":
            addr = str(req.get("address", ""))
            ws = str(req.get("workspace", ""))
            if addr:
                focus_hypr_window(addr, ws)
            print(json.dumps({"type": "switcher_done"}), flush=True)
        elif rtype == "switcher_close":
            addr = str(req.get("address", ""))
            if addr:
                close_hypr_window(addr)
            backend._refresh_clients()
            items = extras.list_switcher_windows(backend.clients_cache, backend.class_to_app)
            print(json.dumps({"type": "switcher_list", "items": items}), flush=True)
        elif rtype == "dock_list":
            backend._refresh_clients()
            items = extras.list_dock_items(backend.apps, backend.class_to_app, backend.clients_cache)
            print(json.dumps({"type": "dock_list", "items": items}), flush=True)
        elif rtype == "dock_launch":
            df = str(req.get("desktopFile", "")).strip()
            addr = str(req.get("address", "")).strip()
            ws = str(req.get("workspace", "")).strip()
            if df:
                extras.spawn_detached([str(DESKTOP_FOCUS_LAUNCH), df])
            elif addr:
                focus_hypr_window(addr, ws)
            print(json.dumps({"type": "dock_launched"}), flush=True)
        elif rtype == "dock_pin":
            df = str(req.get("desktopFile", "")).strip()
            pin = bool(req.get("pin", True))
            extras.update_dock_pin(df, pin)
            backend._refresh_clients()
            items = extras.list_dock_items(backend.apps, backend.class_to_app, backend.clients_cache)
            print(json.dumps({"type": "dock_list", "items": items}), flush=True)
        elif rtype == "control_state":
            print(json.dumps({"type": "control_state", "data": widgets_backend.read_control_center()}), flush=True)
        elif rtype == "control_exec":
            res = widgets_backend.exec_control(req)
            msg_type = "control_brightness" if res.get("partial") else "control_state"
            print(json.dumps({"type": msg_type, "data": res}), flush=True)
        elif rtype == "widgets_state":
            print(json.dumps({"type": "widgets_state", "data": widgets_backend.read_desktop_snapshot()}), flush=True)
        elif rtype == "note_mutate":
            notes = widgets_backend.mutate_note(str(req.get("op", "")), str(req.get("id", "")), str(req.get("text", "")))
            print(json.dumps({"type": "notes_updated", "notes": notes}), flush=True)
        elif rtype == "island_timers":
            print(json.dumps({"type": "island_timers", "timers": widgets_backend.read_island_timers()}), flush=True)
        elif rtype == "capture_run":
            widgets_backend.run_capture(str(req.get("mode", "region")))
            print(json.dumps({"type": "capture_started"}), flush=True)
        elif rtype == "notif_list":
            items, dnd = widgets_backend.read_notif_list()
            print(json.dumps({"type": "notif_list", "items": items, "dnd": dnd}), flush=True)
        elif rtype == "notif_clear_all":
            widgets_backend.notif_clear_all()
        elif rtype == "notif_clear_one":
            idx = int(req.get("index", -1))
            if idx >= 0:
                widgets_backend.notif_clear_one(idx)
        elif rtype == "notif_dnd_toggle":
            dnd = widgets_backend.notif_dnd_toggle()
            print(json.dumps({"type": "notif_dnd", "dnd": dnd}), flush=True)
        elif rtype == "menubar_state":
            print(json.dumps({"type": "menubar_state", "data": widgets_backend.read_menubar_state(backend.class_to_app)}), flush=True)
        elif rtype == "menubar_ws":
            widgets_backend.switch_workspace(int(req.get("id", 1)))
        elif rtype == "wallpaper_list":
            print(json.dumps({"type": "wallpaper_list", "items": widgets_backend.read_wallpapers()}), flush=True)
        elif rtype == "media_focus":
            widgets_backend.focus_media_source(str(req.get("identity", "")), str(req.get("title", "")))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

#!/usr/bin/env python3
"""Telemetry, Weather, To-Do, Control Center, and Capture/OCR backend helpers."""

from __future__ import annotations

import datetime
import json
import os
import re
import shutil
import signal
import subprocess
import threading
import time
import urllib.request
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo

import appmatch
import extras

HOME = Path.home()
XDG_CACHE_HOME = Path(os.environ.get("XDG_CACHE_HOME", HOME / ".cache"))
XDG_CONFIG_HOME = Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config"))

WEATHER_CACHE = XDG_CACHE_HOME / "spotlight" / "weather.json"
NOTES_FILE = XDG_CONFIG_HOME / "spotlight" / "notes.json"
SCREENSHOT_DIR = HOME / "Pictures" / "Screenshots"

_PREV_CPU_TOTAL = 0
_PREV_CPU_IDLE = 0
_WEATHER_LOCK = threading.Lock()
_WEATHER_FETCHING = False

WMO_WEATHER: dict[int, tuple[str, str]] = {
    0: ("Clear Sky", "☀️"),
    1: ("Mainly Clear", "🌤️"),
    2: ("Partly Cloudy", "⛅"),
    3: ("Overcast", "☁️"),
    45: ("Fog", "🌫️"),
    48: ("Rime Fog", "🌫️"),
    51: ("Light Drizzle", "🌦️"),
    53: ("Drizzle", "🌦️"),
    55: ("Dense Drizzle", "🌧️"),
    61: ("Light Rain", "🌦️"),
    63: ("Rain", "🌧️"),
    65: ("Heavy Rain", "⛈️"),
    71: ("Light Snow", "🌨️"),
    73: ("Snow", "❄️"),
    75: ("Heavy Snow", "❄️"),
    80: ("Rain Showers", "🌦️"),
    81: ("Showers", "🌧️"),
    82: ("Heavy Showers", "⛈️"),
    95: ("Thunderstorm", "⛈️"),
    96: ("Thunderstorm & Hail", "⛈️"),
    99: ("Severe Storm", "⛈️"),
}


def _run_cmd(cmd: list[str], timeout: float = 0.8) -> tuple[int, str]:
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout.strip()
    except Exception:
        return 1, ""


def read_cpu_percent() -> int:
    """Compute instantaneous CPU utilization delta from /proc/stat."""
    global _PREV_CPU_TOTAL, _PREV_CPU_IDLE
    try:
        parts = Path("/proc/stat").read_text(encoding="utf-8").splitlines()[0].split()
        vals = [int(x) for x in parts[1:]]
        idle = vals[3] + (vals[4] if len(vals) > 4 else 0)
        total = sum(vals)
        if _PREV_CPU_TOTAL == 0:
            _PREV_CPU_TOTAL, _PREV_CPU_IDLE = total, idle
            return 0
        dt = max(1, total - _PREV_CPU_TOTAL)
        di = max(0, idle - _PREV_CPU_IDLE)
        _PREV_CPU_TOTAL, _PREV_CPU_IDLE = total, idle
        return max(0, min(100, round(100.0 * (dt - di) / dt)))
    except Exception:
        return 0


def read_mem_stats() -> tuple[float, float, int]:
    """Return (used_gb, total_gb, pct) from /proc/meminfo."""
    try:
        info: dict[str, int] = {}
        for line in Path("/proc/meminfo").read_text(encoding="utf-8").splitlines():
            k, v = line.split(":", 1)
            info[k] = int(v.strip().split()[0])
        total_kb = info.get("MemTotal", 1)
        avail_kb = info.get("MemAvailable", total_kb)
        used_kb = max(0, total_kb - avail_kb)
        return round(used_kb / 1048576, 1), round(total_kb / 1048576, 1), round(100.0 * used_kb / total_kb)
    except Exception:
        return 0.0, 0.0, 0


def read_disk_stats() -> tuple[int, int]:
    """Return (used_pct, free_gb) for root filesystem."""
    try:
        st = os.statvfs("/")
        total = st.f_blocks * st.f_frsize
        free = st.f_bavail * st.f_frsize
        used_pct = round(100.0 * (total - free) / max(1, total))
        return used_pct, round(free / (1024 ** 3))
    except Exception:
        return 0, 0


def read_battery() -> tuple[int, str]:
    """Return (percentage, status) from sysfs power_supply."""
    base = Path("/sys/class/power_supply")
    if not base.is_dir():
        return -1, ""
    for dev in sorted(base.iterdir()):
        cap_file = dev / "capacity"
        if cap_file.is_file():
            try:
                pct = int(cap_file.read_text(encoding="utf-8").strip())
                status = (dev / "status").read_text(encoding="utf-8").strip() if (dev / "status").is_file() else ""
                return pct, status
            except Exception:
                pass
    return -1, ""


def read_brightness() -> int:
    """Return backlight percentage from sysfs or brightnessctl."""
    backlight_dir = Path("/sys/class/backlight")
    if backlight_dir.is_dir():
        for dev in sorted(backlight_dir.iterdir()):
            cur_f = dev / "brightness"
            max_f = dev / "max_brightness"
            if cur_f.is_file() and max_f.is_file():
                try:
                    cur = int(cur_f.read_text(encoding="utf-8").strip())
                    mx = int(max_f.read_text(encoding="utf-8").strip())
                    if mx > 0:
                        return max(0, min(100, round(100.0 * cur / mx)))
                except Exception:
                    pass
    rc, out = _run_cmd(["brightnessctl", "-m"], 0.4)
    if rc == 0 and out:
        cols = out.split(",")
        if len(cols) >= 4 and cols[3].endswith("%"):
            try:
                return int(cols[3].rstrip("%"))
            except ValueError:
                pass
    return 75


def read_wifi() -> tuple[bool, str, int, list[dict[str, Any]]]:
    """Return (wifi_enabled, active_ssid, signal_pct, scan_list)."""
    rc_state, state_out = _run_cmd(["nmcli", "radio", "wifi"], 0.4)
    enabled = state_out.strip().lower() == "enabled" if rc_state == 0 else False
    if not enabled:
        return False, "", 0, []

    _, saved_out = _run_cmd(["nmcli", "-t", "-f", "NAME", "connection", "show"], 0.4)
    saved_names = {s.strip() for s in saved_out.splitlines() if s.strip()}

    rc, out = _run_cmd(["nmcli", "-t", "-f", "ACTIVE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list", "--rescan", "no"], 0.8)
    active_ssid = ""
    active_sig = 0
    seen: set[str] = set()
    nets: list[dict[str, Any]] = []
    if rc == 0:
        for line in out.splitlines():
            parts = line.split(":")
            if len(parts) < 3:
                continue
            is_act = parts[0] == "yes"
            ssid = parts[1].strip()
            if not ssid:
                continue
            try:
                sig = int(parts[2])
            except ValueError:
                sig = 0
            sec = parts[3] if len(parts) > 3 else ""
            if is_act:
                active_ssid = ssid
                active_sig = sig
            if ssid not in seen:
                seen.add(ssid)
                nets.append({
                    "ssid": ssid,
                    "signal": sig,
                    "active": is_act,
                    "secured": bool(sec),
                    "saved": ssid in saved_names,
                })
    nets.sort(key=lambda n: (not n["active"], -n["signal"]))
    return True, active_ssid, active_sig, nets[:6]


def read_bluetooth() -> tuple[bool, list[dict[str, Any]]]:
    """Return (bt_powered, paired_and_nearby_devices)."""
    rc, out = _run_cmd(["bluetoothctl", "show"], 0.5)
    powered = "Powered: yes" in out if rc == 0 else False
    if not powered:
        return False, []
    _, paired_out = _run_cmd(["bluetoothctl", "devices", "Paired"], 0.4)
    paired_macs: set[str] = set()
    for line in paired_out.splitlines():
        parts = line.split(" ", 2)
        if len(parts) == 3 and parts[0] == "Device":
            paired_macs.add(parts[1])

    rc2, devs_out = _run_cmd(["bluetoothctl", "devices"], 0.5)
    devices: list[dict[str, Any]] = []
    if rc2 == 0:
        for line in devs_out.splitlines()[:8]:
            parts = line.split(" ", 2)
            if len(parts) == 3 and parts[0] == "Device":
                mac, name = parts[1], parts[2]
                is_paired = mac in paired_macs
                connected = False
                if is_paired:
                    _, info = _run_cmd(["bluetoothctl", "info", mac], 0.35)
                    connected = "Connected: yes" in info
                devices.append({"mac": mac, "name": name, "connected": connected, "paired": is_paired})
    devices.sort(key=lambda d: (not d["connected"], not d["paired"], d["name"].lower()))
    return True, devices[:7]


def read_control_center() -> dict[str, Any]:
    """Collect full Control Center state snapshot cleanly on demand."""
    wifi_on, ssid, sig, nets = read_wifi()
    bt_on, bt_devs = read_bluetooth()
    bright = read_brightness()
    _, pprof = _run_cmd(["powerprofilesctl", "get"], 0.3)
    _, caff_out = _run_cmd(["caelestia", "shell", "idleInhibitor", "isEnabled"], 0.35)

    return {
        "wifiEnabled": wifi_on,
        "wifiSsid": ssid,
        "wifiSignal": sig,
        "wifiNetworks": nets,
        "btEnabled": bt_on,
        "btDevices": bt_devs,
        "brightness": bright,
        "powerProfile": pprof.strip() or "balanced",
        "dndEnabled": _load_dnd(),
        "caffeineEnabled": caff_out.strip().lower() == "true",
    }


def exec_control(req: dict[str, Any]) -> dict[str, Any]:
    """Execute Control Center mutation and return refreshed state."""
    op = str(req.get("op", ""))
    if op == "set_brightness":
        pct = max(3, min(100, int(req.get("value", 75))))
        subprocess.run(["brightnessctl", "set", f"{pct}%"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=0.6)
        return {"partial": True, "brightness": pct}
    if op == "toggle_wifi":
        cur_on, _, _, _ = read_wifi()
        _run_cmd(["nmcli", "radio", "wifi", "off" if cur_on else "on"], 1.5)
    elif op == "connect_wifi":
        ssid = str(req.get("ssid", "")).strip()
        pwd = str(req.get("password", "")).strip()
        if ssid:
            cmd = ["nmcli", "device", "wifi", "connect", ssid]
            if pwd:
                cmd.extend(["password", pwd])
            rc, out = _run_cmd(cmd, 8.0)
            res = read_control_center()
            if rc != 0:
                res["wifiError"] = (out.strip().splitlines()[-1] if out.strip() else "Connection failed")[:60]
            return res
    elif op == "forget_wifi":
        ssid = str(req.get("ssid", "")).strip()
        if ssid:
            _run_cmd(["nmcli", "connection", "delete", ssid], 1.5)
    elif op == "rescan_wifi":
        _run_cmd(["nmcli", "device", "wifi", "rescan"], 3.5)
    elif op == "toggle_bt":
        bt_on, _ = read_bluetooth()
        _run_cmd(["bluetoothctl", "power", "off" if bt_on else "on"], 1.2)
    elif op == "scan_bt":
        extras.spawn_detached(["bluetoothctl", "--timeout", "6", "scan", "on"], isolate_scope=False)
    elif op == "pair_bt":
        mac = str(req.get("mac", "")).strip()
        if mac:
            _run_cmd(["bluetoothctl", "pair", mac], 6.0)
            _run_cmd(["bluetoothctl", "trust", mac], 1.5)
            _run_cmd(["bluetoothctl", "connect", mac], 4.0)
    elif op == "forget_bt":
        mac = str(req.get("mac", "")).strip()
        if mac:
            _run_cmd(["bluetoothctl", "remove", mac], 1.5)
    elif op == "toggle_bt_device":
        mac = str(req.get("mac", "")).strip()
        connected = bool(req.get("connected", False))
        if mac:
            _run_cmd(["bluetoothctl", "disconnect" if connected else "connect", mac], 4.0)
    elif op == "set_wallpaper":
        wpath = str(req.get("path", "")).strip()
        if wpath and Path(wpath).exists():
            extras.spawn_detached(["caelestia", "wallpaper", "-f", wpath], isolate_scope=False)
        return {}
    elif op == "system_action":
        act = str(req.get("action", "")).strip()
        if act == "lock":
            extras.spawn_detached(["qs", "ipc", "-p", str(HOME / ".config/spotlight"), "call", "lock", "lock"], isolate_scope=False)
        elif act == "sleep":
            extras.spawn_detached(["systemctl", "suspend"], isolate_scope=False)
        elif act == "reboot":
            extras.spawn_detached(["systemctl", "reboot"], isolate_scope=False)
        elif act == "poweroff":
            extras.spawn_detached(["systemctl", "poweroff"], isolate_scope=False)
        elif act == "stop_record":
            _reset_recording_state()
            extras.spawn_detached(["caelestia", "record", "-c"], isolate_scope=False)
        elif act == "pause_record":
            toggle_recording_pause()
        return {}
    elif op == "cycle_power_profile":
        _, cur = _run_cmd(["powerprofilesctl", "get"], 0.3)
        order = ["power-saver", "balanced", "performance"]
        cur_s = cur.strip()
        nxt = order[(order.index(cur_s) + 1) % len(order)] if cur_s in order else "balanced"
        _run_cmd(["powerprofilesctl", "set", nxt], 0.4)
    elif op == "toggle_dnd":
        notif_dnd_toggle()
    elif op == "toggle_caffeine":
        _run_cmd(["caelestia", "shell", "idleInhibitor", "toggle"], 0.5)
    elif op == "cycle_audio_output":
        _run_cmd(["caelestia", "shell", "audio", "cycleOutput"], 0.5)
    return read_control_center()


def _refresh_weather_async() -> None:
    global _WEATHER_FETCHING
    with _WEATHER_LOCK:
        if _WEATHER_FETCHING:
            return
        _WEATHER_FETCHING = True

    def _worker() -> None:
        global _WEATHER_FETCHING
        try:
            loc_req = urllib.request.Request("http://ip-api.com/json/?fields=lat,lon,city", headers={"User-Agent": "Quickshell-Spotlight/1.0"})
            with urllib.request.urlopen(loc_req, timeout=3.0) as resp:
                loc = json.loads(resp.read().decode("utf-8"))
            lat, lon, city = float(loc["lat"]), float(loc["lon"]), str(loc.get("city", "Local"))
            url = (
                f"https://api.open-meteo.com/v1/forecast?latitude={lat:.4f}&longitude={lon:.4f}"
                "&current=temperature_2m,apparent_temperature,weather_code,wind_speed_10m,is_day"
                "&hourly=temperature_2m,weather_code&forecast_days=2&timezone=auto"
            )
            w_req = urllib.request.Request(url, headers={"User-Agent": "Quickshell-Spotlight/1.0"})
            with urllib.request.urlopen(w_req, timeout=4.0) as resp:
                raw = json.loads(resp.read().decode("utf-8"))
            cur = raw.get("current", {})
            code = int(cur.get("weather_code", 0))
            cond, icon = WMO_WEATHER.get(code, ("Fair", "🌤️"))
            if not cur.get("is_day", 1) and code in (0, 1):
                icon = "🌙"

            hourly_times = raw.get("hourly", {}).get("time", [])
            hourly_temps = raw.get("hourly", {}).get("temperature_2m", [])
            hourly_codes = raw.get("hourly", {}).get("weather_code", [])
            now_hour_prefix = datetime.datetime.now().strftime("%Y-%m-%dT%H")
            start_idx = 0
            for idx, tstr in enumerate(hourly_times):
                if tstr.startswith(now_hour_prefix):
                    start_idx = idx
                    break
            next_hours = []
            for idx in range(start_idx + 1, min(len(hourly_times), start_idx + 5)):
                h_lbl = hourly_times[idx].split("T")[-1][:5]
                h_icon = WMO_WEATHER.get(int(hourly_codes[idx]), ("", "🌤️"))[1]
                next_hours.append({"time": h_lbl, "temp": round(hourly_temps[idx]), "icon": h_icon})

            payload = {
                "ts": time.time(),
                "city": city,
                "temp": round(float(cur.get("temperature_2m", 0))),
                "feelsLike": round(float(cur.get("apparent_temperature", 0))),
                "wind": round(float(cur.get("wind_speed_10m", 0))),
                "condition": cond,
                "icon": icon,
                "hourly": next_hours,
            }
            WEATHER_CACHE.parent.mkdir(parents=True, exist_ok=True)
            WEATHER_CACHE.write_text(json.dumps(payload), encoding="utf-8")
        except Exception:
            pass
        finally:
            with _WEATHER_LOCK:
                _WEATHER_FETCHING = False

    threading.Thread(target=_worker, daemon=True).start()


def get_weather() -> dict[str, Any]:
    """Return cached Open-Meteo weather snapshot and refresh asynchronously when stale."""
    cached: dict[str, Any] = {
        "city": "Updating...",
        "temp": "--",
        "feelsLike": "--",
        "wind": 0,
        "condition": "Syncing weather",
        "icon": "🌤️",
        "hourly": [],
    }
    stale = True
    if WEATHER_CACHE.is_file():
        try:
            data = json.loads(WEATHER_CACHE.read_text(encoding="utf-8"))
            if isinstance(data, dict) and "temp" in data:
                cached = data
                stale = (time.time() - float(data.get("ts", 0))) > 1200
        except Exception:
            pass
    if stale:
        _refresh_weather_async()
    return cached


def load_notes() -> list[dict[str, Any]]:
    """Read interactive desktop To-Do notes cleanly."""
    if NOTES_FILE.is_file():
        try:
            items = json.loads(NOTES_FILE.read_text(encoding="utf-8"))
            if isinstance(items, list):
                return items
        except Exception:
            pass
    defaults = [
        {"id": "1", "text": "Super+Space for Spotlight", "done": True},
        {"id": "2", "text": "Super+Shift+S for Capture & OCR", "done": False},
        {"id": "3", "text": "Super+Ctrl+C for Control Center", "done": False},
    ]
    save_notes(defaults)
    return defaults


def save_notes(notes: list[dict[str, Any]]) -> list[dict[str, Any]]:
    try:
        NOTES_FILE.parent.mkdir(parents=True, exist_ok=True)
        NOTES_FILE.write_text(json.dumps(notes, indent=2) + "\n", encoding="utf-8")
    except Exception:
        pass
    return notes


def mutate_note(op: str, note_id: str = "", text: str = "") -> list[dict[str, Any]]:
    """Add, toggle, or delete a desktop To-Do note item."""
    notes = load_notes()
    if op == "add" and text.strip():
        notes.insert(0, {"id": str(int(time.time() * 1000)), "text": text.strip(), "done": False})
    elif op == "toggle" and note_id:
        for n in notes:
            if n.get("id") == note_id:
                n["done"] = not bool(n.get("done"))
                break
    elif op == "delete" and note_id:
        notes = [n for n in notes if n.get("id") != note_id]
    return save_notes(notes)


def read_desktop_snapshot() -> dict[str, Any]:
    """Return full Desktop Frosted Glass Widgets payload."""
    cpu = read_cpu_percent()
    ram_used, ram_total, ram_pct = read_mem_stats()
    disk_pct, disk_free = read_disk_stats()
    bat_pct, bat_stat = read_battery()

    clocks = []
    for city, tz_name in (("New York", "America/New_York"), ("London", "Europe/London"), ("Tokyo", "Asia/Tokyo")):
        try:
            now_tz = datetime.datetime.now(ZoneInfo(tz_name))
            clocks.append({"city": city, "time": now_tz.strftime("%H:%M"), "day": now_tz.strftime("%a")})
        except Exception:
            pass

    return {
        "cpu": cpu,
        "ramUsed": ram_used,
        "ramTotal": ram_total,
        "ramPct": ram_pct,
        "diskPct": disk_pct,
        "diskFreeGb": disk_free,
        "batteryPct": bat_pct,
        "batteryStatus": bat_stat,
        "weather": get_weather(),
        "clocks": clocks,
        "notes": load_notes(),
    }


def read_island_timers() -> list[dict[str, Any]]:
    """Return remaining seconds & labels of running Spotlight timers for Dynamic Island."""
    now = time.time()
    out: list[dict[str, Any]] = []
    for t in extras.load_active_timers():
        rem = max(0, int(round(float(t["endTs"]) - now)))
        out.append({
            "pid": t["pid"],
            "label": t["label"],
            "remaining": rem,
            "formatted": extras.format_duration(rem) if rem > 0 else "0s",
        })
    return out


def run_capture(mode: str) -> None:
    """Execute region/fullscreen/window/annotate/ocr/color capture cleanly in background."""
    SCREENSHOT_DIR.mkdir(parents=True, exist_ok=True)
    ts = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
    out_file = SCREENSHOT_DIR / f"Screenshot_{ts}.png"

    if mode == "ocr" and not shutil.which("tesseract"):
        extras.spawn_detached([
            "notify-send", "-u", "normal", "-a", "Screen OCR", "-i", "edit-find",
            "Install Tesseract for OCR", "Run: sudo pacman -S tesseract tesseract-data-eng"
        ], isolate_scope=False)
        return

    if mode == "color":
        script = "sleep 0.14; c=$(hyprpicker -a); [ -n \"$c\" ] && notify-send -a ColorPicker \"Copied Color\" \"$c\""
        extras.spawn_detached(["bash", "-c", script], isolate_scope=False)
        return

    if mode == "region":
        script = (
            f"sleep 0.14; g=$(slurp) || exit 0; "
            f"grim -g \"$g\" {str(out_file)!r} && "
            f"wl-copy -t image/png < {str(out_file)!r} && "
            f"notify-send -a Screenshot -i {str(out_file)!r} 'Region Captured' 'Saved to {str(out_file)} & copied'"
        )
    elif mode == "fullscreen":
        script = (
            f"sleep 0.16; grim {str(out_file)!r} && "
            f"wl-copy -t image/png < {str(out_file)!r} && "
            f"notify-send -a Screenshot -i {str(out_file)!r} 'Screen Captured' 'Saved to {str(out_file)} & copied'"
        )
    elif mode == "window":
        script = (
            f"sleep 0.14; rect=$(hyprctl activewindow -j | python3 -c "
            f"'import json,sys; d=json.load(sys.stdin); print(f\"{{d[\"at\"][0]}},{{d[\"at\"][1]}} {{d[\"size\"][0]}}x{{d[\"size\"][1]}}\")'); "
            f"[ -n \"$rect\" ] && grim -g \"$rect\" {str(out_file)!r} && "
            f"wl-copy -t image/png < {str(out_file)!r} && "
            f"notify-send -a Screenshot -i {str(out_file)!r} 'Window Captured' 'Saved to {str(out_file)} & copied'"
        )
    elif mode == "annotate":
        script = f"sleep 0.14; g=$(slurp) || exit 0; grim -g \"$g\" - | swappy -f -"
    elif mode == "ocr":
        script = (
            "sleep 0.14; g=$(slurp) || exit 0; "
            "txt=$(grim -g \"$g\" - | tesseract stdin stdout -l eng --psm 6 2>/dev/null | sed -e 's/[[:space:]]*$//'); "
            "if [ -n \"$txt\" ]; then printf '%s' \"$txt\" | wl-copy; "
            "notify-send -a 'Screen OCR' 'Text Copied' \"$(printf '%s' \"$txt\" | head -c 140)\"; "
            "else notify-send -a 'Screen OCR' 'No Text Detected' 'Try a clearer selection'; fi"
        )
    elif mode == "record_screen":
        extras.spawn_detached(["caelestia", "record", "-s", "-c"], isolate_scope=False)
        return
    elif mode == "record_region":
        extras.spawn_detached(["caelestia", "record", "-r", "-s", "-c"], isolate_scope=False)
        return
    else:
        return

    extras.spawn_detached(["bash", "-c", script], isolate_scope=False)


# ── Notification Center helpers ───────────────────────────────────────────────

_NOTIF_FILE = Path.home() / ".local/state/caelestia/notifs.json"
_DISMISSED_NOTIF_FILE = Path.home() / ".local/state/caelestia/dismissed_notifs.json"
_DND_STATE_FILE = Path.home() / ".local/state/caelestia/dnd_state.json"


def notif_key(n: dict[str, Any]) -> str:
    return f"{n.get('time','')}|{n.get('summary','')}|{n.get('body','')}"


def _load_dismissed() -> set[str]:
    try:
        return set(json.loads(_DISMISSED_NOTIF_FILE.read_text())) if _DISMISSED_NOTIF_FILE.exists() else set()
    except Exception:
        return set()


def _save_dismissed(keys: set[str]) -> None:
    _DISMISSED_NOTIF_FILE.parent.mkdir(parents=True, exist_ok=True)
    _DISMISSED_NOTIF_FILE.write_text(json.dumps(list(keys)[-200:]))


def read_notif_store() -> list[dict[str, Any]]:
    try:
        raw = json.loads(_NOTIF_FILE.read_text()) if _NOTIF_FILE.exists() else []
    except (OSError, ValueError):
        return []
    return [n for n in raw if isinstance(n, dict)]


def present_notif(n: dict[str, Any], class_to_app: dict[str, Any] | None) -> dict[str, Any]:
    shown = dict(n)
    icon = str(shown.get("appIcon") or "").strip()
    image = str(shown.get("image") or "").strip()
    themed = image[len("image://icon/"):] if image.startswith("image://icon/") else ""
    if themed and not themed.startswith("/"):
        icon = icon or themed
        image = ""
    elif image and not image.startswith(("/", "file://", "image://")):
        icon = icon or image
        image = ""
    app = None
    if class_to_app:
        name = str(shown.get("appName") or "").strip()
        for key in (icon.lower(), "norm:" + appmatch.normalize(name) if name else ""):
            if key and key in class_to_app:
                app = class_to_app[key]
                break
    if app:
        icon = icon or str(app.get("icon") or "")
        if not str(shown.get("appName") or "").strip() or shown.get("appName") == "System":
            shown["appName"] = app["name"]
    shown["appIcon"] = icon
    shown["image"] = image
    return shown


def _load_notifs() -> list[dict[str, Any]]:
    dismissed = _load_dismissed()
    items = [n for n in read_notif_store() if notif_key(n) not in dismissed]
    items.sort(key=lambda x: str(x.get("time", "")), reverse=True)
    return items[:60]


def _load_dnd() -> bool:
    try:
        return json.loads(_DND_STATE_FILE.read_text()).get("enabled", False) if _DND_STATE_FILE.exists() else False
    except Exception:
        return False


def _save_dnd(state: bool) -> None:
    _DND_STATE_FILE.parent.mkdir(parents=True, exist_ok=True)
    _DND_STATE_FILE.write_text(json.dumps({"enabled": state}))


def read_notif_list() -> tuple[list[dict[str, Any]], bool]:
    """Return (notifications, dnd_enabled)."""
    return _load_notifs(), _load_dnd()


def notif_clear_all() -> None:
    """Clear all persistent notifications."""
    _save_dismissed(set())
    _run_cmd(["caelestia", "shell", "notifs", "clear"], 0.4)


def should_skip_toast(notif: dict[str, Any]) -> bool:
    """Return True for redundant banners already represented live in Dynamic Island."""
    app = str(notif.get("appName") or "").strip().lower()
    summary = str(notif.get("summary") or "").strip().lower()
    return app == "caelestia-cli" and summary == "recording started"


def _close_dbus_notif(notif_id: Any) -> None:
    try:
        nid = int(notif_id)
    except (TypeError, ValueError):
        return
    if nid <= 0:
        return
    extras.spawn_detached([
        "dbus-send", "--session", "--dest=org.freedesktop.Notifications",
        "--type=method_call", "/org/freedesktop/Notifications",
        "org.freedesktop.Notifications.CloseNotification", f"uint32:{nid}",
    ], isolate_scope=False)


def notif_clear_one(index: int) -> None:
    """Remove a single notification by index and mark it dismissed permanently."""
    items = _load_notifs()
    if 0 <= index < len(items):
        removed = items.pop(index)
        dismissed = _load_dismissed()
        dismissed.add(notif_key(removed))
        _save_dismissed(dismissed)
        _close_dbus_notif(removed.get("notificationId"))


def notif_dnd_toggle() -> bool:
    """Toggle Spotlight Do Not Disturb. Returns new state."""
    dnd = not _load_dnd()
    _save_dnd(dnd)
    return dnd


_BAT_ALERT_STATE: dict[str, bool] = {"low": False, "crit": False}


def check_battery_alerts(notify_fn: Any | None = None) -> str | None:
    """Check battery percentage and emit low (<=20%) / critical (<=10%) alerts once per discharge cycle."""
    pct, status = read_battery()
    if pct < 0:
        return None
    if status != "Discharging":
        if pct >= 25 or status in ("Charging", "Full"):
            _BAT_ALERT_STATE["low"] = False
            _BAT_ALERT_STATE["crit"] = False
        return None

    sender = notify_fn
    if sender is None:
        sender = lambda urgency, icon, title, body: extras.spawn_detached(
            ["notify-send", "-u", urgency, "-a", "Battery", "-i", icon, title, body],
            isolate_scope=False,
        )

    if pct <= 10:
        if not _BAT_ALERT_STATE["crit"]:
            _BAT_ALERT_STATE["crit"] = True
            _BAT_ALERT_STATE["low"] = True
            sender("critical", "battery-caution", "Critical Battery", f"{pct}% remaining — connect power now")
            return "critical"
    elif pct <= 20:
        if not _BAT_ALERT_STATE["low"]:
            _BAT_ALERT_STATE["low"] = True
            sender("normal", "battery-low", "Low Battery", f"{pct}% remaining — connect charger soon")
            return "low"
    elif pct >= 25:
        _BAT_ALERT_STATE["low"] = False
        _BAT_ALERT_STATE["crit"] = False
    return None


_BT_SIGNAL_RE = re.compile(
    r"/org/bluez/[^/]+/dev_([0-9A-Fa-f_]+):.*'org\.bluez\.Device1'.*'Connected':\s*<(true|false)>"
)


def parse_bt_signal(line: str) -> tuple[str, bool] | None:
    """Parse a gdbus PropertiesChanged line for org.bluez.Device1.Connected."""
    m = _BT_SIGNAL_RE.search(line)
    if not m:
        return None
    mac = m.group(1).replace("_", ":").upper()
    return mac, m.group(2) == "true"


def parse_bt_info_name(info_text: str, fallback_mac: str) -> str:
    """Extract friendly device Alias/Name from `bluetoothctl info` output."""
    name = ""
    for line in info_text.splitlines():
        s = line.strip()
        if s.startswith("Alias:"):
            val = s.split(":", 1)[1].strip()
            if val:
                return val
        elif s.startswith("Name:") and not name:
            name = s.split(":", 1)[1].strip()
    return name or fallback_mac


def notify_bt_connection(mac: str, connected: bool) -> None:
    """Emit Bluetooth connected/disconnected notification for a device MAC."""
    rc, info = _run_cmd(["bluetoothctl", "info", mac], 0.8)
    label = parse_bt_info_name(info if rc == 0 else "", mac)
    title = "Bluetooth Connected" if connected else "Bluetooth Disconnected"
    icon = "bluetooth-active" if connected else "bluetooth-disabled"
    extras.spawn_detached(["notify-send", "-u", "low", "-a", "Bluetooth", "-i", icon, title, label], isolate_scope=False)


# ── macOS MenuBar helpers ─────────────────────────────────────────────────────

_APP_NAME_MAP = {
    "antigravity-ide": "Antigravity",
    "zen": "Zen",
    "zen-browser": "Zen",
    "zen-beta": "Zen",
    "com.mitchellh.ghostty": "Ghostty",
    "dev.zed.Zed": "Zed",
    "org.gnome.Nautilus": "Finder",
    "spotify": "Spotify",
    "google-chrome": "Chrome",
    "chromium": "Chromium",
    "io.missioncenter.MissionCenter": "Activity Monitor",
    "org.telegram.desktop": "Telegram",
}


def _read_battery_info() -> dict[str, Any]:
    bat_dir = Path("/sys/class/power_supply/BAT0")
    if not bat_dir.exists():
        return {"percent": -1, "charging": False}
    try:
        cap = int((bat_dir / "capacity").read_text().strip())
        status = (bat_dir / "status").read_text().strip().lower()
        return {"percent": cap, "charging": status in ("charging", "full")}
    except Exception:
        return {"percent": -1, "charging": False}


def _resolve_app_icon(client: dict[str, Any], class_to_app: dict[str, Any] | None) -> str:
    cls = str(client.get("class") or "").strip()
    if not cls:
        return ""
    entry = appmatch.lookup(class_to_app, client)
    if entry:
        icon = str(entry.get("icon") or "").strip()
        if icon:
            return icon
    return cls.lower()


def _resolve_app_name(client: dict[str, Any], class_to_app: dict[str, Any] | None) -> str:
    cls = str(client.get("class") or "").strip()
    title = str(client.get("title") or "").strip()
    if not cls:
        return "Finder"
    entry = appmatch.lookup(class_to_app, client)
    if entry:
        name = str(entry.get("name") or "").strip()
        if name:
            return name
    if cls in _APP_NAME_MAP:
        return _APP_NAME_MAP[cls]
    low = cls.lower()
    if low.startswith(("chrome-", "crx_")):
        if title:
            return title.split(" - ")[-1].strip()[:24] or "Web App"
        return "Web App"
    return cls.split(".")[-1].replace("-", " ").title()


_REC_STATE: dict[str, Any] = {"pid": 0, "paused": False, "paused_at": 0.0, "paused_total": 0.0}


def _reset_recording_state() -> None:
    _REC_STATE.update({"pid": 0, "paused": False, "paused_at": 0.0, "paused_total": 0.0})


def _find_recorder_pids() -> list[int]:
    """Return sorted PIDs of running gpu-screen-recorder processes via /proc."""
    pids: list[int] = []
    proc_dir = Path("/proc")
    try:
        entries = proc_dir.iterdir()
    except OSError:
        return []
    for entry in entries:
        name = entry.name
        if not name.isdigit():
            continue
        try:
            if (entry / "comm").read_text(encoding="utf-8", errors="ignore").strip() == "gpu-screen-recorder":
                pids.append(int(name))
        except OSError:
            continue
    pids.sort()
    return pids


def toggle_recording_pause() -> bool:
    """Send SIGUSR2 to the active gpu-screen-recorder process and track paused duration."""
    pids = _find_recorder_pids()
    if not pids:
        _reset_recording_state()
        return False
    primary_pid = pids[0]
    now = time.time()
    if _REC_STATE["pid"] != primary_pid:
        _REC_STATE.update({"pid": primary_pid, "paused": False, "paused_at": 0.0, "paused_total": 0.0})
    try:
        os.kill(primary_pid, signal.SIGUSR2)
    except OSError:
        _reset_recording_state()
        return False
    if not _REC_STATE["paused"]:
        _REC_STATE["paused"] = True
        _REC_STATE["paused_at"] = now
    else:
        if _REC_STATE["paused_at"] > 0:
            _REC_STATE["paused_total"] += max(0.0, now - float(_REC_STATE["paused_at"]))
        _REC_STATE["paused"] = False
        _REC_STATE["paused_at"] = 0.0
    return bool(_REC_STATE["paused"])


def read_recording_state() -> dict[str, Any]:
    """Return active recording status, pause state, and active elapsed seconds."""
    pids = _find_recorder_pids()
    if not pids:
        _reset_recording_state()
        return {"active": False, "paused": False, "elapsed": 0}
    first_pid = pids[0]
    if _REC_STATE["pid"] != first_pid:
        _REC_STATE.update({"pid": first_pid, "paused": False, "paused_at": 0.0, "paused_total": 0.0})
    elapsed = 0
    try:
        st = os.stat(f"/proc/{first_pid}")
        end_ts = float(_REC_STATE["paused_at"]) if _REC_STATE["paused"] and _REC_STATE["paused_at"] > 0 else time.time()
        elapsed = max(0, int(end_ts - st.st_ctime - float(_REC_STATE["paused_total"])))
    except OSError:
        elapsed = 0
    return {"active": True, "paused": bool(_REC_STATE["paused"]), "elapsed": elapsed}


def read_menubar_state(class_to_app: dict[str, Any] | None = None) -> dict[str, Any]:
    """Return active app name, workspaces with open app icons, and battery."""
    app_name = "Finder"
    _, aw_out = _run_cmd(["hyprctl", "-j", "activewindow"], 0.3)
    if aw_out.strip():
        try:
            aw = json.loads(aw_out)
            if str(aw.get("class") or "").strip():
                app_name = _resolve_app_name(aw, class_to_app)
        except Exception:
            pass

    active_ws = 1
    _, aws_out = _run_cmd(["hyprctl", "-j", "activeworkspace"], 0.3)
    if aws_out.strip():
        try:
            active_ws = int(json.loads(aws_out).get("id", 1))
        except Exception:
            pass

    ws_apps: dict[int, list[dict[str, str]]] = {}
    _, cl_out = _run_cmd(["hyprctl", "-j", "clients"], 0.3)
    if cl_out.strip():
        try:
            for c in json.loads(cl_out):
                wid = int((c.get("workspace") or {}).get("id", 0))
                cls = str(c.get("class") or "").strip()
                if wid > 0 and cls:
                    bucket = ws_apps.setdefault(wid, [])
                    # Keep up to 4 icons per workspace, avoid duplicate consecutive classes
                    if len(bucket) < 4:
                        bucket.append({
                            "cls": cls,
                            "icon": _resolve_app_icon(c, class_to_app),
                            "name": _APP_NAME_MAP.get(cls, cls.split(".")[-1]),
                        })
        except Exception:
            pass

    occupied: list[int] = list(ws_apps.keys())
    _, ws_out = _run_cmd(["hyprctl", "-j", "workspaces"], 0.3)
    if ws_out.strip():
        try:
            for w in json.loads(ws_out):
                wid = int(w.get("id", 0))
                if wid > 0:
                    occupied.append(wid)
        except Exception:
            pass

    ws_ids = sorted(set(occupied) | {active_ws, 1, 2, 3, 4, 5})[:9]
    workspaces = [{"id": wid, "apps": ws_apps.get(wid, [])} for wid in ws_ids]
    rec = read_recording_state()
    return {
        "appName": app_name,
        "activeWs": active_ws,
        "workspaces": workspaces,
        "battery": _read_battery_info(),
        "recording": rec["active"],
        "recordingPaused": rec["paused"],
        "recordingElapsed": rec["elapsed"],
    }


def read_wallpapers() -> list[str]:
    """Return list of wallpaper file paths under ~/Pictures/Wallpapers and ~/Pictures."""
    exts = {".jpg", ".jpeg", ".png", ".webp"}
    paths: list[str] = []
    seen: set[str] = set()
    for base in (Path.home() / "Pictures/Wallpapers", Path.home() / "Wallpapers"):
        if not base.exists():
            continue
        for p in sorted(base.rglob("*")):
            if p.is_file() and p.suffix.lower() in exts:
                sp = str(p)
                if sp not in seen:
                    seen.add(sp)
                    paths.append(sp)
    return paths


def focus_media_source(identity: str, title: str = "") -> None:
    """Focus the Hyprland window matching the active MPRIS player (Spotify, Zen, Chrome, etc.)."""
    ident = identity.strip().lower()
    t_low = title.strip().lower()
    _, cl_out = _run_cmd(["hyprctl", "-j", "clients"], 0.35)
    if not cl_out.strip():
        return
    try:
        clients = json.loads(cl_out)
    except Exception:
        return

    best_addr = ""
    for c in clients:
        cls = str(c.get("class") or "").lower()
        ctitle = str(c.get("title") or "").lower()
        if t_low and len(t_low) >= 4 and t_low in ctitle:
            best_addr = str(c.get("address") or "")
            break
        if ident and (ident in cls or ident in ctitle):
            best_addr = str(c.get("address") or "")
            break
        if ("zen" in ident or "mozilla" in ident or "firefox" in ident) and "zen" in cls:
            best_addr = str(c.get("address") or "")
            break
        if ("chrom" in ident or "youtube" in ident) and ("chrom" in cls or "youtube" in ctitle):
            best_addr = str(c.get("address") or "")
            break

    if best_addr:
        _run_cmd(["hyprctl", "dispatch", f'hl.dsp.focus({{ window = "address:{best_addr}" }})'], 0.35)


def switch_workspace(ws_id: int) -> None:
    """Switch Hyprland workspace by numeric ID."""
    if ws_id > 0:
        _run_cmd(["hyprctl", "dispatch", f'hl.dsp.focus({{ workspace = "{ws_id}" }})'], 0.3)

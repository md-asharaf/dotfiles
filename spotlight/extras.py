#!/usr/bin/env python3
"""Productivity helpers for Quickshell Spotlight, Clipboard Manager, and App Switcher."""

from __future__ import annotations

import datetime
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path
from typing import Any

import appmatch

HOME = Path.home()
XDG_RUNTIME_DIR = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"))
CLIP_CACHE_DIR = XDG_RUNTIME_DIR / "spotlight-clip"
TIMERS_FILE = XDG_RUNTIME_DIR / "spotlight-timers.json"
ALARM_SOUND = Path("/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga")
COMPLETE_SOUND = Path("/usr/share/sounds/freedesktop/stereo/complete.oga")

IGNORED_SCAN_DIRS = {
    "node_modules",
    ".venv",
    "venv",
    "target",
    "dist",
    "build",
    ".next",
    "__pycache__",
    "vendor",
    ".cache",
}

CLIP_BIN_RE = re.compile(
    r"^\[\[ binary data ([^\]]+?) (png|jpe?g|webp|bmp|gif) (\d+x\d+) \]\]$",
    re.IGNORECASE,
)

# Curated high-signal emoji catalog: (char, slug, keywords)
EMOJI_CATALOG: list[tuple[str, str, str]] = [
    ("😀", "grinning", "smile happy face joy"),
    ("😄", "smile", "happy laugh grin"),
    ("😁", "grin", "happy teeth smile"),
    ("😅", "sweat_smile", "nervous relief haha"),
    ("😂", "joy", "laugh lol funny tears"),
    ("🤣", "rofl", "laugh funny floor"),
    ("😊", "blush", "smile warm kind"),
    ("😉", "wink", "flirt playful"),
    ("😍", "heart_eyes", "love adore crush"),
    ("🥰", "smiling_hearts", "love cute warm"),
    ("😎", "sunglasses", "cool chill awesome"),
    ("🤩", "star_struck", "wow amazed excited"),
    ("🥳", "partying", "celebrate party birthday congrats"),
    ("🤔", "thinking", "hmm question ponder"),
    ("🤨", "raised_eyebrow", "skeptical sus doubt"),
    ("😐", "neutral", "meh flat blank"),
    ("🙄", "rolling_eyes", "ugh annoyed whatever"),
    ("😴", "sleeping", "zzz tired nap sleep"),
    ("🤯", "exploding_head", "mindblown shocked wow"),
    ("😱", "scream", "shocked scared omg"),
    ("😭", "sob", "cry sad tears"),
    ("😤", "triumph", "huff focus determined"),
    ("😡", "rage", "angry mad upset"),
    ("🫡", "salute", "respect sir yes"),
    ("🫠", "melting", "awkward hot help"),
    ("🤝", "handshake", "deal agree partner"),
    ("👍", "thumbsup", "yes ok approve good +1"),
    ("👎", "thumbsdown", "no bad disapprove -1"),
    ("👏", "clap", "applause bravo congrats"),
    ("🙌", "raised_hands", "hooray yay celebrate"),
    ("🙏", "pray", "please thanks grateful namaste"),
    ("✌️", "peace", "victory v two"),
    ("🤞", "crossed_fingers", "luck hope wish"),
    ("🫶", "heart_hands", "love appreciate care"),
    ("💪", "muscle", "strong flex gym power"),
    ("👀", "eyes", "look watch see review"),
    ("🧠", "brain", "smart think ai idea"),
    ("❤️", "heart", "love red like"),
    ("🧡", "orange_heart", "love orange"),
    ("💛", "yellow_heart", "love yellow"),
    ("💚", "green_heart", "love green"),
    ("💙", "blue_heart", "love blue"),
    ("💜", "purple_heart", "love purple"),
    ("🖤", "black_heart", "love dark"),
    ("🤍", "white_heart", "love clean"),
    ("💔", "broken_heart", "sad breakup"),
    ("💯", "100", "perfect score hundred agree"),
    ("🔥", "fire", "hot lit flame streak"),
    ("✨", "sparkles", "magic new shiny clean polish"),
    ("⚡", "zap", "fast lightning power speed"),
    ("💥", "boom", "bang explosion impact"),
    ("🎉", "tada", "party celebrate congrats launch"),
    ("🎊", "confetti", "celebrate party"),
    ("🚀", "rocket", "launch deploy ship fast space"),
    ("🛸", "ufo", "alien space"),
    ("🌟", "star2", "glow star favorite"),
    ("⭐", "star", "favorite rating gold"),
    ("🌈", "rainbow", "color pride sky"),
    ("☀️", "sunny", "sun bright day weather"),
    ("🌙", "moon", "night dark sleep"),
    ("☁️", "cloud", "weather overcast"),
    ("❄️", "snowflake", "cold snow freeze"),
    ("☕", "coffee", "tea cafe break java morning"),
    ("🍵", "tea", "chai green break relax"),
    ("🍕", "pizza", "food eat lunch"),
    ("🍔", "burger", "food eat"),
    ("🎯", "dart", "target goal focus bullseye"),
    ("🏆", "trophy", "win award prize best"),
    ("🥇", "1st_place", "gold winner first"),
    ("🎮", "video_game", "game play controller"),
    ("🎧", "headphones", "music audio listen"),
    ("🎵", "musical_note", "music song audio"),
    ("🔊", "loud_sound", "audio volume speaker"),
    ("🔇", "mute", "silent off no sound"),
    ("💻", "laptop", "computer code dev pc"),
    ("🖥️", "desktop", "monitor screen workstation"),
    ("⌨️", "keyboard", "type input keys"),
    ("🐧", "penguin", "linux arch tux"),
    ("🤖", "robot", "ai bot automation"),
    ("🐛", "bug", "issue debug error fix"),
    ("🛠️", "tools", "fix build config wrench"),
    ("🔧", "wrench", "settings tool config"),
    ("⚙️", "gear", "settings config options"),
    ("🔬", "microscope", "inspect analyze test"),
    ("🧪", "test_tube", "test experiment lab"),
    ("📦", "package", "box build release npm cargo"),
    ("📁", "folder", "directory files"),
    ("📄", "page", "file document"),
    ("📝", "memo", "note edit write todo"),
    ("📋", "clipboard", "copy paste list"),
    ("📌", "pushpin", "pin important save"),
    ("🔍", "mag", "search find inspect"),
    ("🔐", "locked_key", "security auth secret password"),
    ("🔒", "lock", "secure private closed"),
    ("🔓", "unlock", "open unsecure"),
    ("🔑", "key", "password token secret ssh"),
    ("🏷️", "label", "tag release version"),
    ("🔖", "bookmark", "save read later"),
    ("🔗", "link", "url chain hyperlink"),
    ("⏱️", "stopwatch", "timer speed clock fast"),
    ("⏰", "alarm", "timer reminder clock alert"),
    ("⏳", "hourglass", "wait loading time"),
    ("📅", "calendar", "date schedule event"),
    ("✅", "white_check_mark", "done ok yes pass check verified"),
    ("☑️", "ballot_box_check", "check done task"),
    ("❌", "x", "no fail error delete cancel close"),
    ("⛔", "no_entry", "stop block forbid"),
    ("⚠️", "warning", "caution alert danger"),
    ("❗", "exclamation", "important alert bang"),
    ("❓", "question", "help ask unknown"),
    ("💡", "bulb", "idea tip light insight"),
    ("📣", "mega", "announce broadcast notify"),
    ("🔔", "bell", "notification ring alert"),
    ("🗑️", "wastebasket", "trash delete remove"),
    ("➡️", "arrow_right", "next forward right"),
    ("⬅️", "arrow_left", "back prev left"),
    ("⬆️", "arrow_up", "up top increase"),
    ("⬇️", "arrow_down", "down download decrease"),
    ("🔄", "arrows_counterclockwise", "refresh reload sync restart"),
    ("➕", "plus", "add new create"),
    ("➖", "minus", "remove subtract"),
    ("💰", "moneybag", "money dollar price cost"),
    ("💸", "money_with_wings", "spend cost pay"),
    ("📈", "chart_up", "growth analytics stats"),
    ("📉", "chart_down", "drop analytics stats"),
    ("🌐", "globe", "web internet network browser"),
    ("📡", "satellite", "api signal network"),
    ("🐳", "whale", "docker container"),
    ("🦀", "crab", "rust lang"),
    ("🐍", "snake", "python"),
]


def load_git_repos(coding_root: Path) -> list[dict[str, Any]]:
    """Scan coding_root up to depth 3 for Git repositories and read active branch."""
    if not coding_root.is_dir():
        return []
    repos: list[dict[str, Any]] = []
    root_depth = len(coding_root.parts)

    for cur, dirs, _files in os.walk(coding_root):
        cur_path = Path(cur)
        depth = len(cur_path.parts) - root_depth

        if ".git" in dirs or (cur_path / ".git").exists():
            branch = _read_git_branch(cur_path / ".git")
            rel = str(cur_path.relative_to(HOME))
            repos.append({
                "name": cur_path.name,
                "path": str(cur_path),
                "prettyPath": "~/" + rel,
                "parent": cur_path.parent.name,
                "branch": branch,
            })
            dirs[:] = []
            continue

        if depth >= 3:
            dirs[:] = []
            continue

        dirs[:] = sorted(
            d for d in dirs if not d.startswith(".") and d not in IGNORED_SCAN_DIRS
        )

    repos.sort(key=lambda r: (r["name"].lower(), r["prettyPath"].lower()))
    return repos


def _read_git_branch(dot_git: Path) -> str:
    head = dot_git / "HEAD" if dot_git.is_dir() else None
    if not head or not head.is_file():
        return "git"
    try:
        raw = head.read_text(encoding="utf-8", errors="ignore").strip()
        if raw.startswith("ref: refs/heads/"):
            return raw.removeprefix("ref: refs/heads/")
        if raw.startswith("ref: "):
            return raw.split("/")[-1]
        return raw[:7] if raw else "detached"
    except Exception:
        return "git"


def search_emojis(query: str, limit: int = 18) -> list[dict[str, Any]]:
    """Return emoji search results formatted with large Spotlight hero preview."""
    q = query.strip().lower()
    scored: list[tuple[float, tuple[str, str, str]]] = []
    for idx, entry in enumerate(EMOJI_CATALOG):
        ch, slug, kws = entry
        if not q:
            scored.append((100.0 - idx * 0.1, entry))
            continue
        if q == slug or q == ch:
            sc = 120.0
        elif slug.startswith(q):
            sc = 100.0
        elif q in slug:
            sc = 82.0
        elif any(w.startswith(q) for w in kws.split()):
            sc = 74.0
        elif q in kws:
            sc = 60.0
        else:
            continue
        scored.append((sc, entry))

    scored.sort(key=lambda item: item[0], reverse=True)
    results: list[dict[str, Any]] = []
    for sc, (ch, slug, kws) in scored[:limit]:
        nice_name = slug.replace("_", " ").title()
        results.append({
            "id": f"emoji_{slug}",
            "category": "Emoji",
            "title": nice_name,
            "subtitle": f":{slug}:",
            "icon": "face-smile",
            "emojiChar": ch,
            "action": "copy_text",
            "copyText": ch,
            "score": sc,
            "preview": {
                "isHero": True,
                "headline": ch,
                "heroSize": 72,
                "subheadline": f"{nice_name}   •   :{slug}:",
                "kind": "Emoji",
                "primaryLabel": "Copy Emoji",
                "secondaryLabel": "Copy Shortcode",
                "secondaryAction": "copy_expr",
                "exprCopyText": f":{slug}:",
                "meta": [
                    {"label": "Shortcode", "value": f":{slug}:"},
                    {"label": "Keywords", "value": kws},
                ],
            },
        })
    return results


def format_duration(seconds: int) -> str:
    """Format seconds into compact human text like 25m or 1h 05m."""
    seconds = max(1, int(seconds))
    h, rem = divmod(seconds, 3600)
    m, s = divmod(rem, 60)
    parts: list[str] = []
    if h:
        parts.append(f"{h}h")
    if m:
        parts.append(f"{m}m")
    if s or not parts:
        parts.append(f"{s}s")
    return " ".join(parts)


def parse_timer_args(raw: str) -> tuple[int, str] | None:
    """Parse '<duration> [label]' into (seconds, label), e.g. '5m Tea' or '25'."""
    s = raw.strip()
    if not s:
        return None
    token_re = re.compile(
        r"^(\d+(?:\.\d+)?)\s*(s|sec|secs|second|seconds|m|min|mins|minute|minutes|h|hr|hrs|hour|hours)\b",
        re.IGNORECASE,
    )
    total = 0.0
    pos = 0
    matched_any = False
    while pos < len(s):
        while pos < len(s) and s[pos].isspace():
            pos += 1
        m = token_re.match(s[pos:])
        if not m:
            break
        matched_any = True
        val = float(m.group(1))
        unit = m.group(2).lower()[0]
        mult = 3600 if unit == "h" else (60 if unit == "m" else 1)
        total += val * mult
        pos += m.end()

    if not matched_any:
        bare = re.match(r"^(\d+(?:\.\d+)?)(?:\s+(.*))?$", s)
        if not bare:
            return None
        total = float(bare.group(1)) * 60.0
        label = (bare.group(2) or "").strip()
    else:
        label = s[pos:].strip()

    secs = int(round(total))
    if secs <= 0:
        return None
    return secs, label or "Spotlight Timer"


def spawn_detached(
    cmd: list[str],
    cwd: str | None = None,
    isolate_scope: bool = True,
) -> subprocess.Popen[Any]:
    """Launch cmd completely detached from Spotlight's stdio and systemd cgroup."""
    final_cmd = list(cmd)
    if isolate_scope and shutil.which("systemd-run"):
        final_cmd = ["systemd-run", "--user", "--scope", "--slice=app.slice", "--quiet", "--", *final_cmd]
    return subprocess.Popen(
        final_cmd,
        cwd=cwd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )


def _pid_alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def load_active_timers() -> list[dict[str, Any]]:
    """Read running background timers from XDG_RUNTIME_DIR."""
    if not TIMERS_FILE.is_file():
        return []
    try:
        items = json.loads(TIMERS_FILE.read_text(encoding="utf-8"))
    except Exception:
        return []
    now = time.time()
    alive = [
        t for t in items
        if isinstance(t, dict)
        and isinstance(t.get("pid"), int)
        and float(t.get("endTs", 0)) > now
        and _pid_alive(t["pid"])
    ]
    if len(alive) != len(items):
        _save_timers(alive)
    return alive


def _save_timers(items: list[dict[str, Any]]) -> None:
    try:
        TIMERS_FILE.parent.mkdir(parents=True, exist_ok=True)
        TIMERS_FILE.write_text(json.dumps(items), encoding="utf-8")
    except Exception:
        pass


def start_detached_timer(secs: int, label: str) -> None:
    """Spawn a detached timer process with desktop notification and alarm sound."""
    dur_fmt = format_duration(secs)
    end_ts = time.time() + secs
    end_hhmm = datetime.datetime.fromtimestamp(end_ts).strftime("%H:%M:%S")
    sound_path = str(ALARM_SOUND if ALARM_SOUND.exists() else COMPLETE_SOUND)

    worker = f"""
import json, os, shutil, signal, subprocess, sys, time
from pathlib import Path

timers_file = Path({str(TIMERS_FILE)!r})
secs = {secs}
label = {label!r}
dur_fmt = {dur_fmt!r}
sound = {sound_path!r}
pid = os.getpid()

def cleanup():
    try:
        data = json.loads(timers_file.read_text()) if timers_file.is_file() else []
        data = [t for t in data if t.get("pid") != pid]
        timers_file.write_text(json.dumps(data))
    except Exception:
        pass

signal.signal(signal.SIGTERM, lambda *_: (cleanup(), sys.exit(0)))
time.sleep(secs)
cleanup()
subprocess.run([
    "notify-send", "-u", "critical", "-a", "Spotlight",
    "-i", "alarm-symbolic", "Timer Complete", f"{{label}} ({{dur_fmt}})"
])
player = shutil.which("pw-play") or shutil.which("paplay")
if player and Path(sound).exists():
    subprocess.run([player, sound])
"""
    proc = subprocess.Popen(
        [sys.executable, "-c", worker],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    timers = load_active_timers()
    timers.append({"pid": proc.pid, "label": label, "secs": secs, "endTs": end_ts, "durFmt": dur_fmt})
    _save_timers(timers)

    if shutil.which("notify-send"):
        subprocess.Popen(
            [
                "notify-send",
                "-u",
                "normal",
                "-a",
                "Spotlight",
                "-i",
                "alarm-symbolic",
                "Timer Started",
                f"{label} • {dur_fmt} (ends {end_hhmm})",
            ],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )


def cancel_timer(pid: int) -> None:
    """Terminate an active background timer by PID and update timer state."""
    try:
        os.kill(pid, signal.SIGTERM)
    except OSError:
        pass
    timers = [t for t in load_active_timers() if t.get("pid") != pid]
    _save_timers(timers)
    if shutil.which("notify-send"):
        subprocess.Popen(
            ["notify-send", "-u", "low", "-a", "Spotlight", "-i", "alarm-symbolic", "Timer Cancelled", ""],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )


def query_timers(raw_q: str) -> list[dict[str, Any]]:
    """Build Spotlight timer items for active timers, custom durations, or presets."""
    q = raw_q.strip()
    ql = q.lower()
    is_timer = ql.startswith("timer") or ql.startswith("pomo") or ql.startswith("alarm")
    if not is_timer:
        return []

    results: list[dict[str, Any]] = []
    now = time.time()

    # Show active timers first so the user can check or cancel them.
    for t in load_active_timers():
        rem = max(1, int(round(float(t["endTs"]) - now)))
        rem_fmt = format_duration(rem)
        end_str = datetime.datetime.fromtimestamp(t["endTs"]).strftime("%H:%M:%S")
        results.append({
            "id": f"timer_active_{t['pid']}",
            "category": "Timers",
            "title": f"{t['label']} — {rem_fmt} left",
            "subtitle": f"Ends at {end_str} • Select to cancel",
            "icon": "alarm",
            "action": "cancel_timer",
            "timerPid": t["pid"],
            "copyText": rem_fmt,
            "score": 115.0,
            "preview": {
                "isHero": True,
                "headline": rem_fmt,
                "heroSize": 40,
                "subheadline": f"Running: {t['label']}",
                "kind": "Active Timer",
                "primaryLabel": "Cancel Timer",
                "secondaryLabel": "Copy Remaining",
                "secondaryAction": "copy_text",
                "meta": [
                    {"label": "Ends At", "value": end_str},
                    {"label": "Duration", "value": t.get("durFmt", "")},
                ],
            },
        })

    # Extract arguments after keyword ("timer", "timers", "pomo", "pomodoro", "alarm")
    arg_str = re.sub(r"^(?:timers?|pomodoros?|pomo|alarm)\b\s*", "", q, flags=re.IGNORECASE).strip()
    if ql.startswith("pomo") and not arg_str:
        arg_str = "25m Pomodoro Focus"
    elif ql.startswith("pomo") and re.match(r"^\d", arg_str):
        parsed_only = parse_timer_args(arg_str)
        if parsed_only and parsed_only[1] == "Spotlight Timer":
            arg_str = f"{arg_str} Pomodoro Focus"

    parsed = parse_timer_args(arg_str) if arg_str else None
    if parsed:
        secs, label = parsed
        dur_fmt = format_duration(secs)
        end_str = datetime.datetime.fromtimestamp(now + secs).strftime("%H:%M:%S")
        results.append({
            "id": f"timer_start_{secs}_{label}",
            "category": "Timers",
            "title": f"Start {dur_fmt} Timer — {label}",
            "subtitle": f"Rings with alarm & notification at {end_str}",
            "icon": "alarm",
            "action": "start_timer",
            "timerSecs": secs,
            "timerLabel": label,
            "score": 110.0,
            "preview": {
                "isHero": True,
                "headline": dur_fmt,
                "heroSize": 44,
                "subheadline": f"{label}   •   Ends at {end_str}",
                "kind": "Quick Timer",
                "primaryLabel": "Start Timer",
                "secondaryLabel": "",
                "secondaryAction": "",
                "meta": [
                    {"label": "Label", "value": label},
                    {"label": "Ends At", "value": end_str},
                ],
            },
        })
    else:
        presets = [
            (300, "5m Break"),
            (600, "10m Stretch"),
            (900, "15m Quick Focus"),
            (1500, "25m Pomodoro"),
            (2700, "45m Deep Work"),
        ]
        for idx, (secs, label) in enumerate(presets):
            dur_fmt = format_duration(secs)
            end_str = datetime.datetime.fromtimestamp(now + secs).strftime("%H:%M:%S")
            results.append({
                "id": f"timer_preset_{secs}",
                "category": "Timers",
                "title": f"Start {label}",
                "subtitle": f"Ends at {end_str} • Type 'timer 12m Tea' for custom",
                "icon": "alarm",
                "action": "start_timer",
                "timerSecs": secs,
                "timerLabel": label,
                "score": 100.0 - idx,
                "preview": {
                    "isHero": True,
                    "headline": dur_fmt,
                    "heroSize": 42,
                    "subheadline": f"{label}   •   Ends at {end_str}",
                    "kind": "Timer Preset",
                    "primaryLabel": "Start Timer",
                    "secondaryLabel": "",
                    "secondaryAction": "",
                },
            })

    return results


def _run_short(cmd: list[str], timeout: float = 0.25) -> str:
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return res.stdout.strip()
    except Exception:
        return ""


def match_media_actions(query: str) -> list[dict[str, Any]]:
    """Return instant media & volume actions matching Spotlight queries."""
    q = query.strip().lower()
    if len(q) < 2:
        return []

    media_specs = [
        ("media_play_pause", "Play / Pause Media", "Toggle current player playback", "play pause toggle music spotify media", "media-playback-start", ["caelestia", "shell", "mpris", "playPause"]),
        ("media_next", "Next Track", "Skip to next song", "next skip forward track song music spotify media", "media-skip-forward", ["caelestia", "shell", "mpris", "next"]),
        ("media_prev", "Previous Track", "Go back to previous song", "prev previous back track song music spotify media", "media-skip-backward", ["caelestia", "shell", "mpris", "previous"]),
        ("media_play", "Play Media", "Resume playback", "play resume music spotify media", "media-playback-start", ["caelestia", "shell", "mpris", "play"]),
        ("media_pause", "Pause Media", "Pause active player", "pause stop music spotify media", "media-playback-pause", ["caelestia", "shell", "mpris", "pause"]),
        ("audio_mute", "Toggle Audio Mute", "Mute or unmute default speaker", "mute unmute sound audio volume", "audio-volume-muted", ["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]),
        ("audio_vol_up", "Volume Up (+10%)", "Increase output volume", "volume louder up +10 audio sound", "audio-volume-high", ["wpctl", "set-volume", "-l", "1.5", "@DEFAULT_AUDIO_SINK@", "10%+"]),
        ("audio_vol_down", "Volume Down (-10%)", "Decrease output volume", "volume quieter down -10 audio sound", "audio-volume-low", ["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "10%-"]),
    ]

    matches: list[tuple[float, tuple[Any, ...]]] = []
    for spec in media_specs:
        _id, title, sub, kws, _icon, _cmd = spec
        tl = title.lower()
        sc = 0.0
        if tl == q:
            sc = 110.0
        elif tl.startswith(q):
            sc = 95.0
        elif any(w.startswith(q) for w in kws.split()):
            sc = 88.0
        elif q in tl or q in kws:
            sc = 72.0
        if sc > 0:
            matches.append((sc, spec))

    if not matches:
        return []

    player_name = _run_short(["caelestia", "shell", "mpris", "getActive", "identity"], 0.2)
    track_title = _run_short(["caelestia", "shell", "mpris", "getActive", "trackTitle"], 0.2) if player_name and "No active" not in player_name else ""
    vol_str = _run_short(["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"], 0.15)
    now_playing = f"{track_title} ({player_name})" if track_title else (player_name or "No active player")

    results: list[dict[str, Any]] = []
    for sc, (mid, title, sub, _kws, icon, cmd) in matches:
        results.append({
            "id": mid,
            "category": "Media & Audio",
            "title": title,
            "subtitle": f"{now_playing} • {sub}" if track_title and mid.startswith("media_") else sub,
            "icon": icon,
            "action": "run_cmd",
            "cmd": cmd,
            "score": sc,
            "preview": {
                "kind": "Media & Audio Control",
                "meta": [
                    {"label": "Now Playing", "value": now_playing},
                    {"label": "Volume", "value": vol_str or "Default Sink"},
                    {"label": "Action", "value": sub},
                ],
                "primaryLabel": title,
                "secondaryLabel": "",
                "secondaryAction": "",
            },
        })
    return results


def _ensure_clip_thumb(cid: str, ext: str) -> str:
    CLIP_CACHE_DIR.mkdir(parents=True, exist_ok=True)
    norm_ext = "jpg" if ext.lower() == "jpeg" else ext.lower()
    target = CLIP_CACHE_DIR / f"{cid}.{norm_ext}"
    if target.is_file() and target.stat().st_size > 0:
        return str(target)
    try:
        res = subprocess.run(["cliphist", "decode", cid], capture_output=True, timeout=1.5)
        if res.returncode == 0 and res.stdout:
            target.write_bytes(res.stdout)
            return str(target)
    except Exception:
        pass
    return ""


def list_clipboard(query: str = "", limit: int = 50) -> list[dict[str, Any]]:
    """List recent cliphist entries with cached PNG/JPEG thumbnail paths."""
    if not shutil.which("cliphist"):
        return []
    try:
        res = subprocess.run(["cliphist", "list"], capture_output=True, timeout=1.5)
        raw_lines = res.stdout.decode("utf-8", errors="replace").splitlines()
    except Exception:
        return []

    q = query.strip().lower()
    entries: list[dict[str, Any]] = []
    decoded_imgs = 0

    for line in raw_lines:
        if "\t" not in line:
            continue
        cid, raw_snip = line.split("\t", 1)
        m = CLIP_BIN_RE.match(raw_snip.strip())
        is_img = bool(m)

        if q:
            hay = f"image screenshot {m.group(2)} {m.group(3)}".lower() if m else raw_snip.lower()
            if q not in hay:
                continue

        img_path = ""
        if is_img and m:
            size_txt, fmt, dims = m.group(1), m.group(2).lower(), m.group(3)
            if decoded_imgs < 24:
                img_path = _ensure_clip_thumb(cid, fmt)
                decoded_imgs += 1
            title = f"Image ({fmt.upper()} • {dims})"
            kind_lbl = f"{fmt.upper()} Image"
            meta_txt = f"{size_txt} • {dims}"
        else:
            title = " ".join(raw_snip.split()) or "(empty)"
            kind_lbl = "Text Snippet"
            meta_txt = f"{len(raw_snip)} chars"

        entries.append({
            "clipId": cid,
            "rawSnippet": raw_snip,
            "isImage": is_img,
            "imagePath": img_path,
            "title": title,
            "kind": kind_lbl,
            "metaText": meta_txt,
        })
        if len(entries) >= limit:
            break

    return entries


def decode_clip_preview(cid: str, max_chars: int = 12000) -> str:
    """Decode full UTF-8 text preview of a text cliphist item."""
    if not cid or not shutil.which("cliphist"):
        return ""
    try:
        res = subprocess.run(["cliphist", "decode", cid], capture_output=True, timeout=1.0)
        text = res.stdout.decode("utf-8", errors="replace")
        if len(text) > max_chars:
            return text[:max_chars] + "\n… (truncated preview)"
        return text
    except Exception:
        return ""


def copy_clipboard_id(cid: str) -> None:
    """Decode cliphist item raw bytes cleanly onto Wayland clipboard."""
    if not cid or not shutil.which("cliphist") or not shutil.which("wl-copy"):
        return
    try:
        dec = subprocess.run(["cliphist", "decode", cid], capture_output=True, timeout=1.5)
        if dec.returncode == 0:
            subprocess.Popen(
                ["wl-copy"],
                stdin=subprocess.PIPE,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            ).communicate(input=dec.stdout, timeout=1.0)
    except Exception:
        pass


def delete_clipboard_entry(cid: str, raw_snippet: str) -> None:
    """Delete a single entry from cliphist and remove any cached thumbnail."""
    if not cid or not shutil.which("cliphist"):
        return
    try:
        subprocess.run(["cliphist", "delete"], input=f"{cid}\t{raw_snippet}\n", text=True, timeout=1.5)
    except Exception:
        pass
    for p in CLIP_CACHE_DIR.glob(f"{cid}.*"):
        try:
            p.unlink()
        except OSError:
            pass


def wipe_clipboard() -> None:
    """Clear all cliphist entries and clean tmpfs image thumbnail cache."""
    if shutil.which("cliphist"):
        try:
            subprocess.run(["cliphist", "wipe"], timeout=2.0)
        except Exception:
            pass
    if CLIP_CACHE_DIR.is_dir():
        for p in CLIP_CACHE_DIR.iterdir():
            try:
                p.unlink()
            except OSError:
                pass


def list_switcher_windows(
    clients: list[dict[str, Any]],
    class_to_app: dict[str, dict[str, Any]],
) -> list[dict[str, Any]]:
    """Build Alt+Tab window list sorted by focusHistoryID (MRU order)."""
    items: list[tuple[int, dict[str, Any]]] = []
    for c in clients:
        cls = str(c.get("class", "")).strip()
        title = str(c.get("title", "")).strip()
        addr = str(c.get("address", "")).strip()
        if not addr or not title or cls.lower() in {"albert", "quickshell"}:
            continue
        hist_id = int(c.get("focusHistoryID", 999))
        app_meta = appmatch.lookup(class_to_app, c)
        app_name = app_meta["name"] if app_meta else cls.split(".")[-1].capitalize()
        icon = app_meta["icon"] if app_meta else cls.lower()
        ws = str((c.get("workspace") or {}).get("name", ""))
        ws_short = ws.replace("special:scratch-", "Scratch: ").replace("special:", "Special: ")
        if ws_short.isdigit():
            ws_short = f"WS {ws_short}"

        items.append((
            hist_id,
            {
                "address": addr,
                "className": cls,
                "appName": app_name,
                "title": title,
                "icon": icon,
                "workspace": ws,
                "wsLabel": ws_short or "Active",
                "floating": bool(c.get("floating", False)),
            },
        ))

    items.sort(key=lambda pair: pair[0])
    return [entry for _hist, entry in items]


DOCK_PINS_FILE = HOME / ".config/spotlight/dock-pins.json"
DEFAULT_DOCK_PINS = [
    "zen.desktop",
    "com.mitchellh.ghostty.desktop",
    "antigravity-ide.desktop",
    "dev.zed.Zed.desktop",
    "org.gnome.Nautilus.desktop",
    "spotify.desktop",
    "org.telegram.desktop.desktop",
    "whatsapp-linux-desktop.desktop",
]


def load_dock_pins() -> list[str]:
    """Load persisted pinned desktop IDs, writing defaults on first run."""
    if DOCK_PINS_FILE.is_file():
        try:
            data = json.loads(DOCK_PINS_FILE.read_text(encoding="utf-8"))
            if isinstance(data, list):
                return [str(x).strip() for x in data if str(x).strip()]
        except Exception:
            pass
    save_dock_pins(DEFAULT_DOCK_PINS)
    return list(DEFAULT_DOCK_PINS)


def save_dock_pins(pins: list[str]) -> list[str]:
    """Persist deduplicated pinned desktop IDs for the bottom dock."""
    deduped = list(dict.fromkeys(str(p).strip() for p in pins if str(p).strip()))
    try:
        DOCK_PINS_FILE.parent.mkdir(parents=True, exist_ok=True)
        DOCK_PINS_FILE.write_text(json.dumps(deduped, indent=2) + "\n", encoding="utf-8")
    except Exception:
        pass
    return deduped


def update_dock_pin(desktop_file: str, pin: bool) -> list[str]:
    """Pin or unpin a desktop ID cleanly."""
    df = desktop_file.strip()
    if not df:
        return load_dock_pins()
    pins = load_dock_pins()
    if pin:
        if df.lower() not in {p.lower() for p in pins}:
            pins.append(df)
    else:
        pins = [p for p in pins if p.lower() != df.lower()]
    return save_dock_pins(pins)


def list_dock_items(
    apps: list[dict[str, Any]],
    class_to_app: dict[str, dict[str, Any]],
    clients: list[dict[str, Any]],
) -> list[dict[str, Any]]:
    """Build ordered macOS Dock items: Pinned apps + divider + Running unpinned apps."""
    app_by_file = {a["desktop_file"].lower(): a for a in apps}

    # Group running mapped windows by desktop_file (or fallback class) keeping MRU window first.
    running_groups: dict[str, list[dict[str, Any]]] = {}
    sorted_clients = sorted(
        (c for c in clients if c.get("address") and c.get("title")),
        key=lambda c: int(c.get("focusHistoryID", 999)),
    )
    for c in sorted_clients:
        cls = str(c.get("class", "")).strip()
        if not cls or cls.lower() in {"albert", "quickshell"}:
            continue
        app_meta = appmatch.lookup(class_to_app, c)
        key = app_meta["desktop_file"].lower() if app_meta else f"cls:{cls.lower()}"
        running_groups.setdefault(key, []).append(c)

    def make_entry(key: str, app_meta: dict[str, Any] | None, is_pinned: bool) -> dict[str, Any]:
        wins = running_groups.get(key, [])
        top_win = wins[0] if wins else None
        cls = str(top_win.get("class", "")) if top_win else ""
        ws = str((top_win.get("workspace") or {}).get("name", "")) if top_win else ""
        is_active = bool(top_win and int(top_win.get("focusHistoryID", 999)) == 0)
        return {
            "id": key,
            "desktopFile": app_meta["desktop_file"] if app_meta else "",
            "name": app_meta["name"] if app_meta else cls.split(".")[-1].capitalize(),
            "icon": app_meta["icon"] if app_meta else cls.lower(),
            "isPinned": is_pinned,
            "isRunning": bool(wins),
            "isActive": is_active,
            "instanceCount": len(wins),
            "address": str(top_win.get("address", "")) if top_win else "",
            "workspace": ws,
            "isSeparator": False,
        }

    items: list[dict[str, Any]] = []
    pinned_keys: set[str] = set()
    for pin_df in load_dock_pins():
        key = pin_df.lower()
        app_meta = app_by_file.get(key)
        if not app_meta:
            continue
        pinned_keys.add(key)
        items.append(make_entry(key, app_meta, is_pinned=True))

    unpinned_items: list[dict[str, Any]] = []
    for key, wins in running_groups.items():
        if key in pinned_keys:
            continue
        app_meta = app_by_file.get(key)
        unpinned_items.append(make_entry(key, app_meta, is_pinned=False))

    if unpinned_items:
        unpinned_items.sort(key=lambda x: x["name"].lower())
        if items:
            items.append({"id": "__dock_sep__", "isSeparator": True})
        items.extend(unpinned_items)

    return items

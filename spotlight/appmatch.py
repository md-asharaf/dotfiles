from __future__ import annotations

import re
from pathlib import Path
from typing import Any

def normalize(text: str) -> str:
    return re.sub(r"[^a-z0-9]", "", text.lower())


def exec_app_id(raw_exec: str) -> str:
    match = re.search(r"--app-id=([A-Za-z0-9_-]+)", raw_exec)
    return match.group(1) if match else ""


def pid_app_id(pid: int) -> str:
    if not pid or pid <= 0:
        return ""
    try:
        raw = Path(f"/proc/{pid}/cmdline").read_bytes()
    except OSError:
        return ""
    match = re.search(rb"--app-id=([A-Za-z0-9_-]+)", raw)
    return match.group(1).decode() if match else ""


def register_app(class_to_app: dict[str, dict[str, Any]], app: dict[str, Any]) -> None:
    for key in app["classes"]:
        class_to_app.setdefault("norm:" + normalize(key), app)
    class_to_app.setdefault("norm:" + normalize(app["name"]), app)
    if app.get("app_id"):
        class_to_app.setdefault("appid:" + app["app_id"], app)


def lookup(class_to_app: dict[str, dict[str, Any]] | None, client: dict[str, Any]) -> dict[str, Any] | None:
    if not class_to_app:
        return None
    names = [str(client.get("class") or "").strip(), str(client.get("initialClass") or "").strip()]
    found = None
    for name in names:
        if name and name.lower() in class_to_app:
            found = class_to_app[name.lower()]
            break
    if found is None or not found.get("app_id"):
        pid_id = pid_app_id(int(client.get("pid") or 0))
        if pid_id and ("appid:" + pid_id) in class_to_app:
            return class_to_app["appid:" + pid_id]
    if found is not None:
        return found
    for name in names:
        key = "norm:" + normalize(name)
        if name and key in class_to_app:
            return class_to_app[key]
    return None

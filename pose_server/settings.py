from __future__ import annotations

import json
from pathlib import Path
from typing import Any

PROJECT_ROOT = Path(__file__).resolve().parents[1]
SETTINGS_PATH = PROJECT_ROOT / "config" / "game_settings.json"


def load_settings() -> dict[str, Any]:
    if not SETTINGS_PATH.exists():
        return {}
    return json.loads(SETTINGS_PATH.read_text(encoding="utf-8"))


def camera_default_index(settings: dict[str, Any]) -> int:
    camera_settings = settings.get("camera", {})
    return int(camera_settings.get("default_index", 0))


def camera_selection_is_interactive(settings: dict[str, Any]) -> bool:
    camera_settings = settings.get("camera", {})
    selection = str(camera_settings.get("selection", "default")).lower()
    return selection in {"prompt", "select", "user_select", "interactive"}


def stream_debug_pose_to_godot(settings: dict[str, Any]) -> bool:
    camera_settings = settings.get("camera", {})
    return bool(camera_settings.get("stream_debug_pose_to_godot", True))


def debug_pose_hz(settings: dict[str, Any]) -> float:
    camera_settings = settings.get("camera", {})
    value = float(camera_settings.get("debug_pose_hz", 8.0))
    return max(1.0, min(30.0, value))

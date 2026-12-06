"""Small Hyprland IPC helpers used to float/centre RuneCast's own windows.

Hyprland is tiling by default; a parentless settings window would otherwise be
forced into a tile. We ask the compositor (via its Lua IPC) to float and place
only our own class, and only when the active window is the window we just
showed.
"""

from __future__ import annotations

import json
import logging
import os
import shutil
import subprocess
from typing import Optional

log = logging.getLogger(__name__)


def available() -> bool:
    return (shutil.which("hyprctl") is not None
            and bool(os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")))


def _run(args: list[str], timeout: float = 1.2) -> Optional[subprocess.CompletedProcess]:
    try:
        return subprocess.run(args, capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.SubprocessError):
        return None


def active_window() -> Optional[dict]:
    if not available():
        return None
    result = _run(["hyprctl", "activewindow", "-j"])
    if result is None or result.returncode != 0:
        return None
    try:
        data = json.loads(result.stdout)
    except (TypeError, ValueError):
        return None
    return data if isinstance(data, dict) else None


def dispatch(expression: str) -> bool:
    if not available():
        return False
    result = _run(["hyprctl", "dispatch", expression])
    return bool(result is not None and result.returncode == 0)


def float_active() -> bool:
    return dispatch('hl.dsp.window.float({ action = "enable" })')


def resize_active(width: int, height: int) -> bool:
    return dispatch(
        f'hl.dsp.window.resize({{ x = {int(width)}, y = {int(height)}, '
        f'relative = false }})'
    )


def move_active(x: int, y: int) -> bool:
    return dispatch(
        f'hl.dsp.window.move({{ x = {int(x)}, y = {int(y)}, relative = false }})'
    )


def active_is_runecast() -> bool:
    info = active_window()
    if not info:
        return False
    try:
        return info.get("class") == "runecast" and int(info.get("fullscreen", 0)) == 0
    except (TypeError, ValueError):
        return False

"""Linux input backend: global side buttons + hotkeys via evdev.

Wayland deliberately has no global input hooks, so we read the input devices
directly. This is read-only: we never grab a device and never suppress events,
so normal Back/Forward navigation in browsers keeps working.

The desktop check uses Hyprland's IPC (`hyprctl`): if the cursor is over a
mapped window, the side button does nothing. Only over empty wallpaper do we
start drawing. On non-Hyprland compositors the cursor position is unknown, so
the feature still works but cannot tell a window from the desktop.
"""

from __future__ import annotations

import json
import logging
import select
import shutil
import subprocess
import sys
import threading
import time
from typing import Optional

from PySide6.QtCore import QObject, Signal

try:
    import evdev
    from evdev import ecodes
except Exception:  # noqa: BLE001 - optional dependency
    evdev = None
    ecodes = None

log = logging.getLogger(__name__)

IS_LINUX = sys.platform.startswith("linux")

VK_META_LEFT = 125
VK_META_RIGHT = 126
VK_SHIFT_LEFT = 42
VK_SHIFT_RIGHT = 54
VK_R = 19
VK_D = 32
VK_ESC = 1


def _which(name: str) -> Optional[str]:
    return shutil.which(name)


def _run(params: list[str], timeout: float = 1.2) -> Optional[subprocess.CompletedProcess]:
    try:
        return subprocess.run(params, capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.SubprocessError):
        return None


def hyprctl_json(*args: str):
    if _which("hyprctl") is None:
        return None
    result = _run(["hyprctl", *args, "-j"])
    if result is None or result.returncode != 0:
        return None
    try:
        return json.loads(result.stdout)
    except (TypeError, ValueError):
        return None


def cursor_position() -> Optional[tuple[int, int]]:
    if _which("hyprctl") is None:
        return None
    result = _run(["hyprctl", "cursorpos"], timeout=0.8)
    if result is None or result.returncode != 0:
        return None
    try:
        x_text, y_text = result.stdout.strip().split(",")
        return int(float(x_text)), int(float(y_text))
    except (TypeError, ValueError):
        return None


def cursor_over_client(pos: tuple[int, int]) -> bool:
    """True when the pointer is inside a visible Hyprland client."""
    monitors = hyprctl_json("monitors")
    clients = hyprctl_json("clients")
    if not isinstance(monitors, list) or not isinstance(clients, list):
        return False
    x, y = pos
    monitor = None
    for item in monitors:
        try:
            mx = float(item.get("x", 0))
            my = float(item.get("y", 0))
            mw = float(item.get("width", 0))
            mh = float(item.get("height", 0))
        except (TypeError, ValueError):
            continue
        if mx <= x < mx + mw and my <= y < my + mh:
            monitor = item
            break
    if monitor is None:
        return False
    workspace = (monitor.get("activeWorkspace") or {}).get("id")
    monitor_id = monitor.get("id")
    for client in clients:
        try:
            if not client.get("mapped") or client.get("hidden"):
                continue
            if not client.get("visible", True):
                continue
            if (client.get("workspace") or {}).get("id") != workspace:
                continue
            if client.get("monitor") != monitor_id:
                continue
            ax, ay = client.get("at", (0, 0))
            width, height = client.get("size", (0, 0))
            if ax <= x < ax + width and ay <= y < ay + height:
                return True
        except (TypeError, ValueError):
            continue
    return False


def _launcher_running() -> bool:
    """Rofi and friends are layer surfaces, not clients; treat them as a window."""
    for name in ("rofi", "wofi", "fuzzel", "anyrun", "tofi"):
        if _which(name) is None:
            continue
        result = _run(["pgrep", "-x", name], timeout=0.4)
        if result is not None and result.returncode == 0:
            return True
    return False


def _kill_rofi() -> None:
    if _which("pkill") is None:
        return
    try:
        subprocess.Popen(["pkill", "-x", "rofi"],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError:
        pass


class LinuxHooks(QObject):
    side_down = Signal(int)
    side_up = Signal(int)
    cancel = Signal()
    settings_hotkey = Signal()

    def __init__(self) -> None:
        super().__init__()
        self.enabled = True
        self.desktop_only = True
        self.allowed_buttons = {1, 2}
        self.win_r_d = True

        self._activation_pos: Optional[tuple[int, int]] = None
        self._active_button = 0
        self._last_settings = 0.0
        self._meta = False
        self._shift = False
        self._r_down = False
        self._r_deadline = 0.0
        self._devices: dict[str, object] = {}
        self._fd_map: dict[int, object] = {}
        self._thread: Optional[threading.Thread] = None
        self._stop = threading.Event()
        self._last_scan = 0.0
        self._permission_warned = False
        self._read_error_warned = False
        self.available = evdev is not None
        self.devices_found = False
        self._side_codes_set: set[int] = set()
        if ecodes is not None:
            for name in ("BTN_SIDE", "BTN_EXTRA", "BTN_FORWARD", "BTN_BACK"):
                code = getattr(ecodes, name, None)
                if code is not None:
                    self._side_codes_set.add(code)

    # ------------------------------------------------------------------ api

    def start(self) -> None:
        if evdev is None:
            log.error("python-evdev is not installed; Linux global input is disabled")
            self.available = False
            return
        if self._thread is not None and self._thread.is_alive():
            return
        self._stop.clear()
        self._thread = threading.Thread(target=self._run, name="RuneCastLinuxInput",
                                        daemon=True)
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()
        if self._thread is not None:
            self._thread.join(timeout=2.0)
            self._thread = None

    def activation_position(self) -> Optional[tuple[int, int]]:
        return self._activation_pos

    def current_cursor_position(self) -> Optional[tuple[int, int]]:
        return cursor_position()

    # -------------------------------------------------------------- thread

    def _run(self) -> None:
        log.info("Linux evdev input backend started")
        try:
            while not self._stop.is_set():
                now = time.monotonic()
                if now - self._last_scan > 2.0:
                    self._scan()
                    self._last_scan = now
                if not self._devices:
                    self._stop.wait(0.8)
                    continue
                fds = list(self._fd_map.keys())
                try:
                    ready, _, _ = select.select(fds, [], [], 0.5)
                except (OSError, ValueError):
                    self._drop_all()
                    continue
                for fd in ready:
                    device = self._fd_map.get(fd)
                    if device is None:
                        continue
                    try:
                        for event in device.read():
                            self._handle(event)
                    except (OSError, BlockingIOError):
                        self._drop(device)
                    except Exception:  # noqa: BLE001
                        log.exception("evdev read failed")
                        self._drop(device)
        finally:
            self._drop_all()
            log.info("Linux evdev input backend stopped")

    def _scan(self) -> None:
        try:
            paths = evdev.list_devices()
        except Exception:  # noqa: BLE001
            return
        for path in paths:
            if path in self._devices:
                continue
            try:
                device = evdev.InputDevice(path)
            except PermissionError:
                if not self._permission_warned:
                    self._permission_warned = True
                    log.error(
                        "No access to %s. Add your user to the 'input' group and "
                        "re-login, or create a udev rule.", path,
                    )
                continue
            except Exception:  # noqa: BLE001
                continue
            try:
                caps = device.capabilities()
                keys = set(caps.get(ecodes.EV_KEY, []))
                rels = set(caps.get(ecodes.EV_REL, []))
                side_codes = {
                    c for c in (
                        getattr(ecodes, "BTN_SIDE", None),
                        getattr(ecodes, "BTN_EXTRA", None),
                        getattr(ecodes, "BTN_FORWARD", None),
                        getattr(ecodes, "BTN_BACK", None),
                    ) if c is not None
                }
                is_mouse = bool(keys & side_codes) or (
                    ecodes.BTN_LEFT in keys and (ecodes.REL_X in rels or ecodes.REL_Y in rels)
                )
                is_keyboard = all(k in keys for k in (ecodes.KEY_A, ecodes.KEY_D,
                                                      ecodes.KEY_R, ecodes.KEY_ESC))
                if not (is_mouse or is_keyboard):
                    device.close()
                    continue
                self._devices[path] = device
                self._fd_map[device.fd] = device
                self.devices_found = True
                log.info("evdev: %s (%s)", device.name,
                         "mouse" if is_mouse else "keyboard")
            except Exception:  # noqa: BLE001
                device.close()

    def _drop(self, device) -> None:
        path = getattr(device, "path", None)
        try:
            device.close()
        except Exception:  # noqa: BLE001
            pass
        if path is not None:
            self._devices.pop(path, None)
        self._fd_map.pop(getattr(device, "fd", -1), None)

    def _drop_all(self) -> None:
        for device in list(self._devices.values()):
            self._drop(device)
        self._devices.clear()
        self._fd_map.clear()

    # ------------------------------------------------------------- events

    def _handle(self, event) -> None:
        if event.type == ecodes.EV_KEY:
            self._key(event.code, event.value)

    def _key(self, code: int, value: int) -> None:
        if code in (VK_META_LEFT, VK_META_RIGHT):
            if value == 1:
                self._meta = True
            elif value == 0:
                self._meta = False
        elif code in (VK_SHIFT_LEFT, VK_SHIFT_RIGHT):
            if value == 1:
                self._shift = True
            elif value == 0:
                self._shift = False
        elif code == VK_R:
            if value == 1:
                self._r_down = True
                if self.win_r_d and self._meta:
                    if self._shift:
                        self._trigger_settings()
                    else:
                        self._r_deadline = time.monotonic() + 0.55
            elif value == 0:
                self._r_down = False
        elif code == VK_D:
            if value == 1 and self.win_r_d and self._meta and self._r_down:
                if 0.0 < self._r_deadline and time.monotonic() <= self._r_deadline:
                    self._r_deadline = 0.0
                    self._trigger_settings()
        elif code == VK_ESC:
            if value == 1 and self._active_button:
                self.cancel.emit()

        # Side mouse buttons (BTN_SIDE=275, BTN_EXTRA=276, ...).
        if code in self._side_codes_set:
            self._side_button(code, value)

    def _side_button(self, code: int, value: int) -> None:
        button = 1 if code in (
            getattr(ecodes, "BTN_SIDE", -1), getattr(ecodes, "BTN_BACK", -2)
        ) else 2
        if value == 1:
            if not self.enabled or self._active_button or button not in self.allowed_buttons:
                return
            pos = cursor_position()
            if self.desktop_only:
                if _launcher_running():
                    return
                if pos is not None and cursor_over_client(pos):
                    return
            self._activation_pos = pos
            self._active_button = button
            self.side_down.emit(button)
        elif value == 0:
            if self._active_button == button:
                self._active_button = 0
                self.side_up.emit(button)

    def _trigger_settings(self) -> None:
        now = time.monotonic()
        if now - self._last_settings < 0.7:
            return
        self._last_settings = now
        _kill_rofi()
        self.settings_hotkey.emit()

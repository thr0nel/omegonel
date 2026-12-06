"""Global low-level input hooks (Windows).

We install WH_MOUSE_LL + WH_KEYBOARD_LL only while RuneCast runs:

* XBUTTON1/XBUTTON2 (mouse back/forward) start/finish the rune overlay when
  the desktop is focused;
* Esc / right click cancels an active drawing;
* Win+R+D opens the rune settings (the tiny Run dialog is closed immediately).

No typed text is recorded or stored. The keyboard hook only observes R/D/Esc
and the Win modifier state.
"""

from __future__ import annotations

import ctypes
import logging
import sys
import threading
import time
from ctypes import wintypes
from typing import Optional

from PySide6.QtCore import QObject, Signal

log = logging.getLogger(__name__)

IS_WINDOWS = sys.platform == "win32"

if IS_WINDOWS:
    user32 = ctypes.WinDLL("user32", use_last_error=True)
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)

    LRESULT = ctypes.c_ssize_t
    HHOOK = ctypes.c_void_p
    HWND = wintypes.HWND
    HINSTANCE = wintypes.HINSTANCE
    HOOKPROC = ctypes.WINFUNCTYPE(LRESULT, ctypes.c_int, wintypes.WPARAM, wintypes.LPARAM)
    WNDENUMPROC = ctypes.WINFUNCTYPE(wintypes.BOOL, HWND, wintypes.LPARAM)

    ULONG_PTR = ctypes.c_size_t

    class POINT(ctypes.Structure):
        _fields_ = [("x", wintypes.LONG), ("y", wintypes.LONG)]

    class MSLLHOOKSTRUCT(ctypes.Structure):
        _fields_ = [
            ("pt", POINT),
            ("mouseData", wintypes.DWORD),
            ("flags", wintypes.DWORD),
            ("time", wintypes.DWORD),
            ("dwExtraInfo", ULONG_PTR),
        ]

    class KBDLLHOOKSTRUCT(ctypes.Structure):
        _fields_ = [
            ("vkCode", wintypes.DWORD),
            ("scanCode", wintypes.DWORD),
            ("flags", wintypes.DWORD),
            ("time", wintypes.DWORD),
            ("dwExtraInfo", ULONG_PTR),
        ]

    user32.SetWindowsHookExW.argtypes = [ctypes.c_int, HOOKPROC, HINSTANCE, wintypes.DWORD]
    user32.SetWindowsHookExW.restype = HHOOK
    user32.UnhookWindowsHookEx.argtypes = [HHOOK]
    user32.UnhookWindowsHookEx.restype = wintypes.BOOL
    user32.CallNextHookEx.argtypes = [HHOOK, ctypes.c_int, wintypes.WPARAM, wintypes.LPARAM]
    user32.CallNextHookEx.restype = LRESULT
    user32.GetModuleHandleW.argtypes = [wintypes.LPCWSTR]
    user32.GetModuleHandleW.restype = HINSTANCE
    user32.GetMessageW.argtypes = [ctypes.POINTER(wintypes.MSG), HWND, wintypes.UINT, wintypes.UINT]
    user32.GetMessageW.restype = wintypes.BOOL
    user32.PostThreadMessageW.argtypes = [wintypes.DWORD, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM]
    user32.PostThreadMessageW.restype = wintypes.BOOL
    user32.GetForegroundWindow.restype = HWND
    user32.GetShellWindow.restype = HWND
    user32.GetClassNameW.argtypes = [HWND, wintypes.LPWSTR, ctypes.c_int]
    user32.GetClassNameW.restype = ctypes.c_int
    user32.GetWindowTextW.argtypes = [HWND, wintypes.LPWSTR, ctypes.c_int]
    user32.GetWindowTextW.restype = ctypes.c_int
    user32.IsWindowVisible.argtypes = [HWND]
    user32.IsWindowVisible.restype = wintypes.BOOL
    user32.PostMessageW.argtypes = [HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM]
    user32.PostMessageW.restype = wintypes.BOOL
    user32.GetWindowThreadProcessId.argtypes = [HWND, ctypes.POINTER(wintypes.DWORD)]
    user32.GetWindowThreadProcessId.restype = wintypes.DWORD
    user32.GetAsyncKeyState.argtypes = [ctypes.c_int]
    user32.GetAsyncKeyState.restype = ctypes.c_short
    user32.EnumWindows.argtypes = [WNDENUMPROC, wintypes.LPARAM]
    user32.EnumWindows.restype = wintypes.BOOL
    user32.PeekMessageW.argtypes = [ctypes.POINTER(wintypes.MSG), HWND,
                                    wintypes.UINT, wintypes.UINT, wintypes.UINT]
    user32.PeekMessageW.restype = wintypes.BOOL
    kernel32.GetCurrentThreadId.restype = wintypes.DWORD
    kernel32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    kernel32.OpenProcess.restype = wintypes.HANDLE
    kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
    kernel32.QueryFullProcessImageNameW.argtypes = [wintypes.HANDLE, wintypes.DWORD,
                                                   wintypes.LPWSTR, ctypes.POINTER(wintypes.DWORD)]
    kernel32.QueryFullProcessImageNameW.restype = wintypes.BOOL

    WH_KEYBOARD_LL = 13
    WH_MOUSE_LL = 14
    HC_ACTION = 0
    WM_KEYDOWN = 0x0100
    WM_KEYUP = 0x0101
    WM_SYSKEYDOWN = 0x0104
    WM_SYSKEYUP = 0x0105
    WM_MOUSEMOVE = 0x0200
    WM_LBUTTONDOWN = 0x0201
    WM_LBUTTONUP = 0x0202
    WM_RBUTTONDOWN = 0x0204
    WM_XBUTTONDOWN = 0x020B
    WM_XBUTTONUP = 0x020C
    WM_QUIT = 0x0012
    WM_CLOSE = 0x0010
    VK_ESCAPE = 0x1B
    VK_LWIN = 0x5B
    VK_RWIN = 0x5C
    VK_R = 0x52
    VK_D = 0x44
    LLKHF_INJECTED = 0x10
    LLMHF_INJECTED = 0x01

    DESKTOP_CLASSES = {"Progman", "WorkerW", "SHELLDLL_DefView", "SysListView32"}
    RUN_TITLES = {
        "run", "выполнить", "ausführen", "exécuter", "ejecutar", "esegui",
        "uitvoeren", "executar", "uruchom", "виконати", "実行", "실행",
        "运行", "運行",
    }
    PROCESS_QUERY_LIMITED_INFORMATION = 0x1000


def is_desktop_foreground() -> bool:
    if not IS_WINDOWS:
        return True
    try:
        hwnd = user32.GetForegroundWindow()
        if not hwnd:
            return False
        if hwnd == user32.GetShellWindow():
            return True
        buf = ctypes.create_unicode_buffer(256)
        user32.GetClassNameW(hwnd, buf, 256)
        return buf.value in DESKTOP_CLASSES
    except Exception:  # noqa: BLE001
        log.exception("is_desktop_foreground failed")
        return False


def _window_title(hwnd: HWND) -> str:
    buf = ctypes.create_unicode_buffer(512)
    user32.GetWindowTextW(hwnd, buf, 512)
    return buf.value


def _window_class(hwnd: HWND) -> str:
    buf = ctypes.create_unicode_buffer(256)
    user32.GetClassNameW(hwnd, buf, 256)
    return buf.value


def _process_name(hwnd: HWND) -> str:
    pid = wintypes.DWORD()
    user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
    if not pid.value:
        return ""
    handle = kernel32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, pid.value)
    if not handle:
        return ""
    try:
        buf = ctypes.create_unicode_buffer(1024)
        size = wintypes.DWORD(1024)
        if kernel32.QueryFullProcessImageNameW(handle, 0, buf, ctypes.byref(size)):
            return buf.value.rsplit("\\", 1)[-1].lower()
    finally:
        kernel32.CloseHandle(handle)
    return ""


def close_run_dialog() -> None:
    """Close the Explorer Run dialog, which Win+R inevitably opens."""
    if not IS_WINDOWS:
        return
    found: list[int] = []

    @WNDENUMPROC
    def callback(hwnd, _lparam):  # type: ignore[no-untyped-def]
        try:
            if not user32.IsWindowVisible(hwnd):
                return True
            if _window_class(hwnd) != "#32770":
                return True
            title = _window_title(hwnd)
            if title.strip().lower() in RUN_TITLES:
                found.append(hwnd)
        except Exception:  # noqa: BLE001
            pass
        return True

    try:
        user32.EnumWindows(callback, 0)
        for hwnd in found:
            user32.PostMessageW(hwnd, WM_CLOSE, 0, 0)
    except Exception:  # noqa: BLE001
        log.exception("Could not close the Run dialog")


class NullHooks(QObject):
    """Used on non-Windows systems so the UI still runs for development."""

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

    def start(self) -> None:
        log.info("Input hooks are Windows-only; running without them")

    def stop(self) -> None:
        pass

    def activation_position(self):
        return None


class Win32Hooks(QObject):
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

        self._thread: Optional[threading.Thread] = None
        self._thread_id = 0
        self._ready = threading.Event()
        self._mouse_hook: Optional[int] = None
        self._key_hook: Optional[int] = None
        self._mouse_proc = None
        self._key_proc = None
        self._active_button = 0
        self._swallow_up = 0
        self._r_deadline = 0.0
        self._stopping = False

    # ------------------------------------------------------------------ api

    def start(self) -> None:
        if not IS_WINDOWS:
            return
        if self._thread and self._thread.is_alive():
            return
        self._stopping = False
        self._ready.clear()
        self._thread = threading.Thread(target=self._run, name="RuneCastInput", daemon=True)
        self._thread.start()
        if not self._ready.wait(2.0):
            log.error("Input hook thread did not become ready")

    def activation_position(self):
        return None

    def stop(self) -> None:
        self._stopping = True
        if not IS_WINDOWS:
            return
        if self._thread_id:
            try:
                user32.PostThreadMessageW(self._thread_id, WM_QUIT, 0, 0)
            except Exception:  # noqa: BLE001
                log.exception("Could not stop hook thread")
        if self._thread:
            self._thread.join(timeout=1.5)

    # -------------------------------------------------------------- internals

    def _run(self) -> None:
        self._thread_id = int(kernel32.GetCurrentThreadId())
        hinst = user32.GetModuleHandleW(None)
        self._mouse_proc = HOOKPROC(self._mouse_callback)
        self._key_proc = HOOKPROC(self._key_callback)
        self._mouse_hook = user32.SetWindowsHookExW(WH_MOUSE_LL, self._mouse_proc, hinst, 0)
        self._key_hook = user32.SetWindowsHookExW(WH_KEYBOARD_LL, self._key_proc, hinst, 0)
        if not self._mouse_hook or not self._key_hook:
            log.error("SetWindowsHookEx failed: %s", ctypes.get_last_error())
        # Force the thread message queue into existence before signalling ready;
        # otherwise an immediate stop() could race PostThreadMessageW.
        peek = wintypes.MSG()
        user32.PeekMessageW(ctypes.byref(peek), None, 0, 0, 0)
        self._ready.set()

        msg = wintypes.MSG()
        try:
            while not self._stopping:
                result = user32.GetMessageW(ctypes.byref(msg), None, 0, 0)
                if result <= 0:
                    break
                user32.TranslateMessage(ctypes.byref(msg))
                user32.DispatchMessageW(ctypes.byref(msg))
        except Exception:  # noqa: BLE001
            log.exception("Input hook message loop crashed")
        finally:
            try:
                if self._mouse_hook:
                    user32.UnhookWindowsHookEx(self._mouse_hook)
                if self._key_hook:
                    user32.UnhookWindowsHookEx(self._key_hook)
            except Exception:  # noqa: BLE001
                pass
            self._mouse_hook = self._key_hook = None
            log.info("Input hooks stopped")

    def _call_next(self, n_code: int, w_param: int, l_param: int) -> int:
        return int(user32.CallNextHookEx(None, n_code, w_param, l_param))

    def _mouse_callback(self, n_code: int, w_param: int, l_param: int) -> int:
        try:
            if n_code == HC_ACTION:
                info = ctypes.cast(l_param, ctypes.POINTER(MSLLHOOKSTRUCT)).contents
                if not (info.flags & LLMHF_INJECTED):
                    if w_param == WM_XBUTTONDOWN:
                        button = (int(info.mouseData) >> 16) & 0xFFFF
                        if self._side_down(button):
                            return 1
                    elif w_param == WM_XBUTTONUP:
                        button = (int(info.mouseData) >> 16) & 0xFFFF
                        if self._side_up(button):
                            return 1
                    elif w_param in (WM_LBUTTONDOWN, WM_LBUTTONUP) and self._active_button:
                        # Drawing is a "mouse chord": swallow stray left clicks so
                        # they cannot select desktop icons underneath.
                        return 1
                    elif w_param == WM_RBUTTONDOWN and self._active_button:
                        button = self._active_button
                        self._active_button = 0
                        self._swallow_up = button
                        self.cancel.emit()
                        return 1
        except Exception:  # noqa: BLE001
            log.exception("Mouse hook callback failed")
        return self._call_next(n_code, w_param, l_param)

    def _key_callback(self, n_code: int, w_param: int, l_param: int) -> int:
        try:
            if n_code == HC_ACTION and w_param in (WM_KEYDOWN, WM_SYSKEYDOWN):
                info = ctypes.cast(l_param, ctypes.POINTER(KBDLLHOOKSTRUCT)).contents
                if not (info.flags & LLKHF_INJECTED):
                    vk = int(info.vkCode)
                    if vk == VK_ESCAPE and self._active_button:
                        button = self._active_button
                        self._active_button = 0
                        self._swallow_up = button
                        self.cancel.emit()
                        return 1
                    if self.win_r_d and vk in (VK_R, VK_D):
                        win_down = bool(
                            (user32.GetAsyncKeyState(VK_LWIN) & 0x8000) or
                            (user32.GetAsyncKeyState(VK_RWIN) & 0x8000)
                        )
                        now = time.monotonic()
                        if vk == VK_R and win_down:
                            self._r_deadline = now + 0.55
                        elif vk == VK_D and win_down:
                            r_down = bool(user32.GetAsyncKeyState(VK_R) & 0x8000)
                            if r_down and 0.0 < self._r_deadline and now <= self._r_deadline:
                                self._r_deadline = 0.0
                                self.settings_hotkey.emit()
                                return 1
        except Exception:  # noqa: BLE001
            log.exception("Keyboard hook callback failed")
        return self._call_next(n_code, w_param, l_param)

    def _side_down(self, button: int) -> bool:
        if not self.enabled or button not in self.allowed_buttons:
            return False
        if self.desktop_only and not is_desktop_foreground():
            return False
        if self._active_button:
            return False
        self._active_button = button
        self._swallow_up = 0
        self.side_down.emit(button)
        return True

    def _side_up(self, button: int) -> bool:
        if button == self._active_button:
            self._active_button = 0
            self.side_up.emit(button)
            return True
        if button == self._swallow_up:
            self._swallow_up = 0
            return True
        return False


def create_hooks() -> QObject:
    if IS_WINDOWS:
        return Win32Hooks()
    if sys.platform.startswith("linux"):
        try:
            from .linux_input import LinuxHooks
            return LinuxHooks()
        except Exception:  # noqa: BLE001
            log.exception("Could not initialise the Linux input backend")
    return NullHooks()

"""Application wiring: hooks -> overlay -> rune matching -> launch."""

from __future__ import annotations

import ctypes
import logging
import shutil
import subprocess
import sys
import threading
from pathlib import Path
from typing import Optional

from PySide6.QtCore import QObject, QPoint, QTimer
from PySide6.QtGui import QCursor, QGuiApplication
from PySide6.QtNetwork import QLocalServer, QLocalSocket
from PySide6.QtWidgets import QApplication, QMenu, QMessageBox, QSystemTrayIcon

from . import hooks_win, launcher, render, theme
from .config import ConfigStore
from .overlay import OverlayWindow, ToastWindow
from .settings_ui import SettingsWindow

log = logging.getLogger(__name__)

SINGLE_INSTANCE_NAME = "RuneCast.SingleInstance"


def _assets_dir() -> Path:
    frozen = getattr(sys, "_MEIPASS", None)
    if frozen:
        return Path(frozen) / "assets"
    return Path(__file__).resolve().parent.parent / "assets"


class RuneCastApp(QObject):
    def __init__(self, app: QApplication, store: ConfigStore,
                 hidden: bool = False) -> None:
        super().__init__()
        self.app = app
        self.store = store
        self.config = store.config
        self._linux = sys.platform.startswith("linux")
        self._interactive = self._linux
        self.overlay = OverlayWindow(self.config, interactive=self._interactive)
        self.toast = ToastWindow()
        self.settings = SettingsWindow(store)
        self.hooks = hooks_win.create_hooks()
        self._paused = False
        self._hidden = hidden
        self._first_run = store.first_run
        self._tray: Optional[QSystemTrayIcon] = None
        self._tray_menu: Optional[QMenu] = None
        self._pause_action = None

        self._server = QLocalServer(self)
        QLocalServer.removeServer(SINGLE_INSTANCE_NAME)
        if self._server.listen(SINGLE_INSTANCE_NAME):
            self._server.newConnection.connect(self._on_ipc_connection)
        else:
            log.warning("Could not start single-instance server")

        self._build_tray()
        self._connect()

        # Mark the first run as seen so onboarding does not repeat forever.
        if self._first_run:
            self.store.save()

        self.apply_config()
        self.hooks.start()

        if self._first_run:
            if not self._hidden:
                QTimer.singleShot(250, self.settings.show_and_raise)
            QTimer.singleShot(900, self._welcome)
        elif not self._hidden and (not self._tray or not QSystemTrayIcon.isSystemTrayAvailable()):
            QTimer.singleShot(250, self.settings.show_and_raise)
        if self._linux:
            QTimer.singleShot(1500, self._check_linux_input)

    # ------------------------------------------------------------------ setup

    def _build_tray(self) -> None:
        if not QSystemTrayIcon.isSystemTrayAvailable():
            log.info("System tray is not available")
            return
        tray = QSystemTrayIcon(render.make_icon(), self)
        tray.setToolTip("RuneCast · руны на рабочем столе")
        menu = QMenu()
        open_action = menu.addAction("Открыть настройки")
        open_action.triggered.connect(self.settings.show_and_raise)
        self._pause_action = menu.addAction("Пауза")
        self._pause_action.setCheckable(True)
        self._pause_action.toggled.connect(self.set_paused)
        menu.addSeparator()
        quit_action = menu.addAction("Выход")
        quit_action.triggered.connect(self.quit)
        tray.setContextMenu(menu)
        tray.activated.connect(self._on_tray_activated)
        tray.show()
        self._tray = tray
        self._tray_menu = menu

    def _connect(self) -> None:
        self.hooks.side_down.connect(self._on_side_down)
        self.hooks.side_up.connect(self._on_side_up)
        self.hooks.cancel.connect(self._on_cancel)
        self.hooks.settings_hotkey.connect(self._on_settings_hotkey)
        self.settings.config_changed.connect(self.apply_config)
        self.settings.quit_requested.connect(self.quit)
        self.settings.notify.connect(self._notify)

    def _on_tray_activated(self, reason: QSystemTrayIcon.ActivationReason) -> None:
        if reason in (QSystemTrayIcon.Trigger, QSystemTrayIcon.DoubleClick):
            self.settings.show_and_raise()

    def _welcome(self) -> None:
        self._notify(
            "RuneCast запущен",
            "Удерживайте боковую кнопку мыши на пустом рабочем столе и ведите курсор по точкам.",
            "info",
            duration=5.5,
        )

    # --------------------------------------------------------------- settings

    def apply_config(self) -> None:
        cfg = self.store.config
        self.hooks.enabled = not self._paused
        self.hooks.desktop_only = cfg.desktop_only
        self.hooks.allowed_buttons = cfg.allowed_buttons()
        self.hooks.win_r_d = cfg.win_r_d
        self.overlay.apply_config(cfg)
        if self._pause_action is not None:
            self._pause_action.blockSignals(True)
            self._pause_action.setChecked(self._paused)
            self._pause_action.blockSignals(False)

    def set_paused(self, paused: bool) -> None:
        self._paused = bool(paused)
        if self._paused:
            self.overlay.cancel()
        self.apply_config()
        self.store.save()
        if self._tray is not None:
            self._tray.setToolTip(
                "RuneCast · на паузе" if self._paused else "RuneCast · руны на рабочем столе"
            )
        self._notify(
            "Пауза" if self._paused else "Руны снова активны",
            "Рисование отключено" if self._paused else "Зажмите боковую кнопку мыши на рабочем столе",
            "info",
        )

    # ----------------------------------------------------------------- input

    def _activation_point(self) -> QPoint:
        getter = getattr(self.hooks, "activation_position", None)
        if callable(getter):
            position = getter()
            if position is not None:
                return QPoint(int(position[0]), int(position[1]))
        return QCursor.pos()

    def _on_side_down(self, button: int) -> None:
        if self._paused:
            return
        self._begin_rune(button, self._activation_point())

    def _begin_rune(self, button: int, pos: QPoint) -> None:
        if self._paused or self.overlay.is_active:
            return
        screen = QGuiApplication.screenAt(pos) or QGuiApplication.primaryScreen()
        self.overlay.begin(screen, button, start_global=pos)

    def _on_side_up(self, button: int) -> None:
        self._finish_active()

    def _finish_active(self) -> None:
        if not self.overlay.is_active:
            return
        points = self.overlay.end_drawing()
        if not points:
            return
        log.info("Rune pattern: %s", points)
        self._resolve_points(points)

    def _resolve_points(self, points) -> None:
        rune = self.config.match(points)
        if rune is None:
            self.overlay.set_result("error")
            self._notify(
                "Руна не распознана",
                "Win+R+D — открыть настройки и добавить рисунок",
                "error",
                duration=2.8,
            )
            return
        try:
            launcher.launch_rune(rune)
        except Exception as exc:  # noqa: BLE001
            log.exception("Could not launch rune %s", rune.name)
            self.overlay.set_result("error")
            self._notify("Не удалось запустить", str(exc), "error", duration=3.8)
            return
        self.overlay.set_result("ok")
        self._notify(f"Запускаю · {rune.name}", rune.target, "ok", duration=2.0)

    def _on_cancel(self) -> None:
        self.overlay.cancel()

    def _on_settings_hotkey(self) -> None:
        # Win+R opens Explorer's Run box before we ever see the D. Close it on
        # the next few event-loop turns, then show our window.
        self.overlay.cancel()
        QTimer.singleShot(40, hooks_win.close_run_dialog)
        QTimer.singleShot(200, hooks_win.close_run_dialog)
        QTimer.singleShot(420, hooks_win.close_run_dialog)
        QTimer.singleShot(700, hooks_win.close_run_dialog)
        if QApplication.activeModalWidget() is not None:
            # A rune editor is open; don't rebuild the settings window underneath.
            return
        if self._linux:
            # Let rofi/another launcher die and release the keyboard first.
            QTimer.singleShot(80, self.settings.show_and_raise)
        else:
            self.settings.show_and_raise()

    # ------------------------------------------------------------------- misc

    def _notify(self, title: str, subtitle: str, kind: str,
                duration: float = 0.0) -> None:
        if self._linux:
            if shutil.which("notify-send") is None:
                log.info("notify-send is missing: %s / %s", title, subtitle)
                return
            timeout = int((duration or (3.8 if kind == "error" else 2.4)) * 1000)
            command = ["notify-send", "-a", "RuneCast", "-t", str(timeout)]
            if kind == "error":
                command += ["-u", "critical"]
            icon = _assets_dir() / "icon.png"
            if icon.exists():
                command += ["-i", str(icon)]
            command += [title, subtitle or ""]
            try:
                subprocess.Popen(command, stdout=subprocess.DEVNULL,
                                 stderr=subprocess.DEVNULL)
            except OSError:
                log.exception("notify-send failed")
            return

        screen = QGuiApplication.screenAt(QCursor.pos()) or QGuiApplication.primaryScreen()
        self.toast.show_message(title, subtitle, kind, screen=screen,
                                duration=duration or (3.8 if kind == "error" else 2.4))

    def _check_linux_input(self) -> None:
        if not getattr(self.hooks, "available", True):
            self._notify(
                "Глобальный ввод недоступен",
                "Не установлен python-evdev. Запустите install.sh и войдите заново.",
                "error",
                duration=7.0,
            )
        elif hasattr(self.hooks, "devices_found") and not self.hooks.devices_found:
            self._notify(
                "Нет доступа к мыши",
                "Добавьте пользователя в группу input и войдите заново, чтобы работала боковая кнопка.",
                "error",
                duration=7.0,
            )

    def _on_ipc_connection(self) -> None:
        while self._server.hasPendingConnections():
            socket = self._server.nextPendingConnection()
            if socket is None:
                continue
            socket.readyRead.connect(lambda s=socket: self._read_ipc(s))
            socket.disconnected.connect(socket.deleteLater)
            if socket.bytesAvailable():
                self._read_ipc(socket)

    def _read_ipc(self, socket: QLocalSocket) -> None:
        data = bytes(socket.readAll()).decode("utf-8", "ignore")
        for line in data.splitlines():
            parts = line.strip().split()
            if not parts:
                continue
            command = parts[0]
            if command in ("show", "settings"):
                self.settings.show_and_raise()
            elif command == "begin":
                try:
                    button = int(parts[1]) if len(parts) > 1 else 1
                except ValueError:
                    button = 1
                pos: QPoint | None = None
                if len(parts) > 3:
                    try:
                        pos = QPoint(int(float(parts[2])), int(float(parts[3])))
                    except ValueError:
                        pos = None
                if pos is None:
                    getter = getattr(self.hooks, "current_cursor_position", None)
                    if callable(getter):
                        position = getter()
                        if position is not None:
                            pos = QPoint(int(position[0]), int(position[1]))
                if pos is None:
                    pos = QCursor.pos()
                if self._linux and self.config.desktop_only:
                    try:
                        from . import linux_input
                        if (linux_input._launcher_running()
                                or linux_input.cursor_over_client((pos.x(), pos.y()))):
                            continue
                    except Exception:  # noqa: BLE001
                        pass
                self._begin_rune(button, pos)
            elif command == "end":
                self._finish_active()
            elif command == "cancel":
                self._on_cancel()
            elif command == "pause":
                self.set_paused(not self._paused)
            elif command == "quit":
                self.quit()
            elif command == "ping":
                pass
            else:
                self.settings.show_and_raise()
        socket.disconnectFromServer()

    def quit(self) -> None:
        log.info("Quitting RuneCast")
        try:
            self.overlay.cancel()
            self.hooks.stop()
            self.store.save()
            if self._tray is not None:
                self._tray.hide()
            self._server.close()
        finally:
            self.app.quit()


def _install_exception_hooks(app: RuneCastApp) -> None:
    def hook(exc_type, exc, tb):  # type: ignore[no-untyped-def]
        if issubclass(exc_type, KeyboardInterrupt):
            sys.__excepthook__(exc_type, exc, tb)
            return
        log.error("Unhandled exception", exc_info=(exc_type, exc, tb))
        try:
            app._notify("Ошибка RuneCast", str(exc)[:140], "error", duration=4.5)
        except Exception:  # noqa: BLE001
            pass

    sys.excepthook = hook

    def thread_hook(args):  # type: ignore[no-untyped-def]
        log.error("Unhandled thread exception in %s", args.thread,
                  exc_info=(args.exc_type, args.exc_value, args.exc_traceback))

    threading.excepthook = thread_hook


def _set_windows_app_id() -> None:
    if sys.platform != "win32":
        return
    try:
        ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID("RuneCast.Desktop.1")
    except Exception:  # noqa: BLE001
        pass


def _acquire_single_instance(show: bool = True) -> bool:
    """Return True when this process should continue."""
    socket = QLocalSocket()
    socket.connectToServer(SINGLE_INSTANCE_NAME)
    if socket.waitForConnected(250):
        socket.write(b"show\n" if show else b"ping\n")
        socket.waitForBytesWritten(400)
        socket.disconnectFromServer()
        return False
    return True


def _send_trigger(action: str, extra: list[str]) -> int:
    """CLI entry used by Hyprland binds or the desktop launcher."""
    from PySide6.QtCore import QCoreApplication

    QCoreApplication.instance() or QCoreApplication([])
    socket = QLocalSocket()
    socket.connectToServer(SINGLE_INSTANCE_NAME)
    if not socket.waitForConnected(500):
        print("RuneCast is not running", file=sys.stderr)
        return 1
    if action == "begin":
        button = extra[0] if extra and extra[0].isdigit() else "1"
        pos = None
        if len(extra) >= 3:
            try:
                pos = (int(float(extra[1])), int(float(extra[2])))
            except ValueError:
                pos = None
        if pos is None:
            try:
                from .linux_input import cursor_position
                pos = cursor_position()
            except Exception:  # noqa: BLE001
                pos = None
        payload = f"begin {button}"
        if pos is not None:
            payload += f" {pos[0]} {pos[1]}"
    else:
        payload = action
    socket.write((payload + "\n").encode("utf-8"))
    socket.waitForBytesWritten(600)
    socket.disconnectFromServer()
    return 0


def main(argv: list[str] | None = None) -> int:
    argv = list(sys.argv if argv is None else argv)
    from .logging_setup import setup_logging

    setup_logging()
    _set_windows_app_id()

    if "--version" in argv:
        print("RuneCast 1.0")
        return 0

    if "--trigger" in argv:
        index = argv.index("--trigger")
        action = argv[index + 1] if index + 1 < len(argv) else "settings"
        return _send_trigger(action, argv[index + 2:])

    app = QApplication(argv)
    app.setApplicationName("RuneCast")
    app.setApplicationDisplayName("RuneCast")
    app.setOrganizationName("RuneCast")
    app.setDesktopFileName("runecast")
    app.setQuitOnLastWindowClosed(False)
    app.setStyle("Fusion")
    app.setWindowIcon(render.make_icon())
    check_icon = _assets_dir() / "check.svg"
    app.setStyleSheet(theme.qss(str(check_icon).replace("\\", "/") if check_icon.exists() else ""))

    hidden = "--hidden" in argv
    if not _acquire_single_instance(show=not hidden):
        return 0

    store = ConfigStore()
    store.load()

    try:
        runecast = RuneCastApp(app, store, hidden=hidden)
    except Exception as exc:  # noqa: BLE001
        log.exception("Could not start RuneCast")
        QMessageBox.critical(None, "RuneCast",
                             f"Не удалось запустить RuneCast:\n{exc}")
        return 1
    _install_exception_hooks(runecast)

    if "--settings" in argv:
        QTimer.singleShot(50, runecast.settings.show_and_raise)

    return app.exec()

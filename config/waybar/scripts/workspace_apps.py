#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Иконки приложений на фоне номеров занятых рабочих столов Waybar.

Скрипт слушает события Hyprland и пересобирает файл
~/.config/waybar/workspaces-apps.css, который импортируется из style.css.
Waybar (при "reload_style_on_change": true) сам подхватывает изменения.

Правила есть у всех занятых столов. Активный стол просто не применяет
своё правило благодаря :not(.active), поэтому переключение между уже
существующими столами не вызывает перезагрузку CSS и не моргает.
"""

import fcntl
import hashlib
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

HOME = Path.home()
CONFIG_HOME = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config")
CACHE_HOME = Path(os.environ.get("XDG_CACHE_HOME") or HOME / ".cache")

WAYBAR_DIR = CONFIG_HOME / "waybar"
OUT_FILE = WAYBAR_DIR / "workspaces-apps.css"
CACHE_DIR = CACHE_HOME / "waybar-ws-apps"
LOCK_FILE = CACHE_DIR / ".lock"

# Насколько сильно приглушать иконку, чтобы белая цифра читалась поверх неё.
ICON_ALPHA = 1
ICON_SIZE = 16  # px, вписывается в кружок 18x18
ICON_STYLE_VERSION = 2  # менять при изменении обработки иконок (сбрасывает кэш)
# Светлый контур делает тёмные иконки (например, foot) заметными на тёмном баре.
ICON_OUTLINE = "#bcd6cf"

ICON_BASES = [
    HOME / ".local/share/icons",
    HOME / ".icons",
    Path("/usr/share/icons"),
]
# Papirus даёт узнаваемые цветные иконки почти для всех приложений.
ICON_THEMES = ["Papirus-Dark", "Papirus", "Papirus-Light", "hicolor", "Adwaita", "breeze", "breeze-dark", "default"]
ICON_SIZES = ["64x64", "48x48", "32x32", "24x24", "22x22", "scalable", "16x16"]
ICON_EXTS = ["svg", "png", "xpm"]

# Иногда WM_CLASS не совпадает с именем иконки.
ICON_ALIASES = {
    "vesktop": "vesktop",
    "telegramdesktop": "telegram",
    "org.telegram.desktop": "telegram",
    "code-oss": "code",
    "com.visualstudio.code.oss": "code",
    "brave-browser": "brave",
    "google-chrome": "google-chrome",
    "chromium-browser": "chromium",
    "org.gnome.nautilus": "nautilus",
    "org.kde.dolphin": "dolphin",
    "org.kde.konsole": "utilities-terminal",
    "org.kde.kolourpaint": "kolourpaint",
    "org.keepassxc.keepassxc": "keepassxc",
    "obs": "obs",
    "mpv": "mpv",
    "foot": "foot",
    "kitty": "kitty",
    "firefox": "firefox",
    "steam": "steam",
}

RELEVANT_EVENTS = {
    # События, меняющие состав столов/окон. Переключение между уже
    # существующими столами сюда НЕ входит: CSS-правила для всех столов
    # уже в файле, а активный стол скрывает иконку через :not(.active).
    "createworkspace", "createworkspacev2",
    "destroyworkspace", "destroyworkspacev2",
    "moveworkspace", "moveworkspacev2",
    "renameworkspace",
    "openwindow", "closewindow",
    "movewindow", "movewindowv2",
    "monitoradded", "monitoraddedv2", "monitorremoved",
    "configreloaded",
}

# Эти события сдвигают нумерацию кнопок (nth-child), поэтому обрабатываем
# их сразу, не дожидаясь debounce, чтобы иконки не успели «прыгнуть».
IMMEDIATE_EVENTS = {
    "createworkspace", "createworkspacev2",
    "destroyworkspace", "destroyworkspacev2",
    "moveworkspace", "moveworkspacev2",
    "renameworkspace",
}

_desktop_map = None
_icon_cache = {}
_dim_cache = {}
_generate_lock = threading.Lock()
_magick = shutil.which("magick") or shutil.which("convert")


# ---------------------------------------------------------------------------
# Hyprland
# ---------------------------------------------------------------------------

def _hypr_env():
    env = os.environ.copy()
    if env.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return env

    runtime = Path(env.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")
    candidates = []
    for base in (runtime / "hypr", Path("/tmp/hypr")):
        if base.is_dir():
            candidates.extend(base.glob("*/.socket2.sock"))
    if candidates:
        newest = max(candidates, key=lambda p: p.stat().st_mtime)
        env["HYPRLAND_INSTANCE_SIGNATURE"] = newest.parent.name
    return env


ENV = _hypr_env()


def hypr_json(*args):
    """Запросить JSON у Hyprland через hyprctl. None при ошибке."""
    try:
        proc = subprocess.run(
            ["hyprctl", "-j", *args],
            capture_output=True,
            text=True,
            timeout=5,
            env=ENV,
        )
        if proc.returncode != 0 or not proc.stdout.strip():
            return None
        return json.loads(proc.stdout)
    except (OSError, subprocess.TimeoutExpired, json.JSONDecodeError):
        return None


def socket2_path():
    sig = ENV.get("HYPRLAND_INSTANCE_SIGNATURE")
    if not sig:
        return None
    runtime = Path(ENV.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")
    for base in (runtime / "hypr", Path("/tmp/hypr")):
        path = base / sig / ".socket2.sock"
        if path.exists():
            return path
    return None


# ---------------------------------------------------------------------------
# Поиск иконок
# ---------------------------------------------------------------------------

def desktop_icon_map():
    """WM_CLASS -> имя иконки из .desktop-файлов."""
    global _desktop_map
    if _desktop_map is not None:
        return _desktop_map

    result = {}
    app_dirs = [
        HOME / ".local/share/applications",
        Path("/usr/share/applications"),
        Path("/var/lib/flatpak/exports/share/applications"),
    ]
    wm_re = re.compile(r"^StartupWMClass=(.+?)\s*$", re.MULTILINE)
    icon_re = re.compile(r"^Icon=(.+?)\s*$", re.MULTILINE)

    for directory in app_dirs:
        if not directory.is_dir():
            continue
        try:
            entries = directory.glob("*.desktop")
            for entry in entries:
                try:
                    text = entry.read_text(errors="ignore")
                except OSError:
                    continue
                wm = wm_re.search(text)
                icon = icon_re.search(text)
                if wm and icon:
                    result.setdefault(wm.group(1).lower(), icon.group(1))
        except OSError:
            continue

    _desktop_map = result
    return result


def candidate_icon_names(window_class):
    cls = (window_class or "").lower().strip()
    if not cls:
        return []

    names = []

    def add(name):
        if name and name not in names:
            names.append(name)

    add(ICON_ALIASES.get(cls))
    add(desktop_icon_map().get(cls))
    add(cls)

    # org.telegram.desktop -> telegram, com.spotify.Client -> spotify
    stripped = cls
    for prefix in ("io.github.", "org.", "com.", "io.", "net.", "github."):
        if stripped.startswith(prefix):
            stripped = stripped[len(prefix):]
            break
    stripped = re.sub(r"\.desktop$", "", stripped)
    add(stripped)

    parts = sorted(cls.split("."), key=len, reverse=True)
    for part in parts:
        if part not in {"com", "org", "io", "net", "github", "desktop", "client", "app", "application"}:
            add(part)

    add(ICON_ALIASES.get(stripped))
    return names


def find_icon(name):
    for base in ICON_BASES:
        if not base.is_dir():
            continue
        for theme in ICON_THEMES:
            for size in ICON_SIZES:
                for ext in ICON_EXTS:
                    path = base / theme / size / "apps" / f"{name}.{ext}"
                    if path.is_file():
                        return path

    # Общая иконка-заглушка
    for base in ICON_BASES:
        if not base.is_dir():
            continue
        for theme in ICON_THEMES:
            for size in ICON_SIZES:
                for ext in ICON_EXTS:
                    path = base / theme / size / "mimetypes" / f"{name}.{ext}"
                    if path.is_file():
                        return path

    for ext in ICON_EXTS:
        path = Path("/usr/share/pixmaps") / f"{name}.{ext}"
        if path.is_file():
            return path
    return None


def resolve_icon(window_class):
    if window_class in _icon_cache:
        return _icon_cache[window_class]

    icon = None
    for name in candidate_icon_names(window_class):
        icon = find_icon(name)
        if icon:
            break

    if icon is None:
        icon = find_icon("application-x-executable")

    _icon_cache[window_class] = icon
    return icon


def dimmed_icon(src):
    """Сделать полупрозрачную PNG-копию иконки, чтобы цифра читалась."""
    key = str(src)
    if key in _dim_cache:
        return _dim_cache[key]

    if _magick is None:
        _dim_cache[key] = src
        return src

    try:
        stat = src.stat()
    except OSError:
        _dim_cache[key] = src
        return src

    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    digest = hashlib.sha1(
        f"{key}:{stat.st_mtime_ns}:{ICON_ALPHA}:{ICON_STYLE_VERSION}".encode()
    ).hexdigest()[:16]
    stem = re.sub(r"[^A-Za-z0-9_.-]", "_", src.stem)[:40]
    dst = CACHE_DIR / f"{stem}-{digest}.png"

    if not dst.is_file():
        try:
            subprocess.run(
                [
                    _magick,
                    "-background", "none",
                    "-density", "384",
                    str(src),
                    "-resize", "64x64",
                    "-write", "mpr:base",
                    "+delete",
                    "-size", "64x64", f"xc:{ICON_OUTLINE}",
                    "(", "mpr:base", "-alpha", "extract",
                    "-morphology", "Dilate", "Disk:1.5",
                    "-blur", "0x1", ")",
                    "-alpha", "off",
                    "-compose", "CopyOpacity", "-composite",
                    "mpr:base",
                    "-compose", "over", "-composite",
                    "-channel", "A",
                    "-evaluate", "multiply", str(ICON_ALPHA),
                    "+channel",
                    "-depth", "8",
                    str(dst),
                ],
                check=True,
                capture_output=True,
                timeout=20,
            )
        except (OSError, subprocess.SubprocessError):
            # Если контур не получился — хотя бы просто приглушим иконку.
            try:
                subprocess.run(
                    [
                        _magick,
                        "-background", "none",
                        "-density", "384",
                        str(src),
                        "-resize", "64x64",
                        "-channel", "A",
                        "-evaluate", "multiply", str(ICON_ALPHA),
                        "+channel",
                        "-depth", "8",
                        str(dst),
                    ],
                    check=True,
                    capture_output=True,
                    timeout=20,
                )
            except (OSError, subprocess.SubprocessError):
                dst = src  # совсем не вышло — используем исходник

    _dim_cache[key] = dst
    return dst


# ---------------------------------------------------------------------------
# Генерация CSS
# ---------------------------------------------------------------------------

def css_class(value):
    return re.sub(r"([^A-Za-z0-9_-])", r"\\\1", value)


def workspace_sort_key(workspace):
    wid = workspace.get("id", 0)
    if isinstance(wid, int) and wid > 0:
        return (0, wid, workspace.get("name", ""))
    return (1, 0, workspace.get("name", ""))


def pick_window_class(workspace, clients_by_ws):
    wid = workspace.get("id")
    clients = clients_by_ws.get(wid, [])
    if not clients:
        return None

    # lastwindow — последнее сфокусированное окно на этом столе.
    last = workspace.get("lastwindow")
    if last:
        for client in clients:
            if client.get("address") == last:
                return client.get("class")

    # Иначе — самое недавно использованное окно.
    clients = sorted(clients, key=lambda c: c.get("focusHistoryID", 9999))
    return clients[0].get("class")


def build_css(workspaces, clients):
    clients_by_ws = {}
    for client in clients:
        wid = (client.get("workspace") or {}).get("id")
        clients_by_ws.setdefault(wid, []).append(client)

    groups = {}
    for workspace in workspaces:
        name = workspace.get("name", "")
        if name.startswith("special:"):
            continue
        groups.setdefault(workspace.get("monitor", ""), []).append(workspace)

    lines = [
        "/* Сгенерировано ~/.config/waybar/scripts/workspace_apps.py — не редактировать вручную. */",
        "",
    ]

    for monitor, monitor_workspaces in groups.items():
        monitor_workspaces = sorted(monitor_workspaces, key=workspace_sort_key)

        for index, workspace in enumerate(monitor_workspaces, start=1):
            if workspace.get("windows", 0) <= 0:
                continue

            window_class = pick_window_class(workspace, clients_by_ws)
            if not window_class:
                continue

            source = resolve_icon(window_class)
            if source is None:
                continue

            icon = dimmed_icon(source)
            # Правило есть у всех столов, включая активный. Но :not(.active)
            # не даёт ему примениться, пока стол активен: мятный кружок
            # остаётся чистым, а при переключении иконка появляется мгновенно,
            # без перегенерации CSS.
            selector = (
                f'window#waybar.{css_class(monitor)} #workspaces '
                f'button:nth-child({index}):not(.active):not(.empty):not(.urgent) label'
            )
            lines.extend(
                [
                    f"{selector} {{",
                    f'    background-image: url("{icon.as_uri()}");',
                    f"    background-size: {ICON_SIZE}px {ICON_SIZE}px;",
                    "    background-position: center;",
                    "    background-repeat: no-repeat;",
                    "    text-shadow: 0 0 3px rgba(0, 0, 0, 1), 0 0 1px rgba(0, 0, 0, 1);",
                    "}",
                    "",
                ]
            )

    return "\n".join(lines)


def write_if_changed(css):
    try:
        old = OUT_FILE.read_text()
    except OSError:
        old = None

    if css == old:
        return False

    # Пишем напрямую (не через rename): waybar's CssReloadHelper реагирует
    # на событие CHANGES_DONE_HINT у наблюдаемого файла.
    OUT_FILE.write_text(css)
    return True


def generate():
    # Не допускаем параллельных пересборок из таймера, но ждём, если
    # другая пересборка уже идёт (она занимает миллисекунды).
    if not _generate_lock.acquire(timeout=2.0):
        return
    try:
        workspaces = hypr_json("workspaces")
        if workspaces is None:
            return  # Hyprland временно недоступен — не стираем прошлый CSS

        clients = hypr_json("clients") or []
        write_if_changed(build_css(workspaces, clients))
    except OSError as exc:
        print(f"workspace_apps: {exc}", file=sys.stderr)
    finally:
        _generate_lock.release()


# ---------------------------------------------------------------------------
# Демон
# ---------------------------------------------------------------------------

def schedule_generate(delay=0.15):
    timer = threading.Timer(delay, generate)
    timer.daemon = True
    timer.start()


def watch():
    while True:
        path = socket2_path()
        if path is None:
            time.sleep(2)
            generate()
            continue

        try:
            sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            sock.connect(str(path))
        except OSError:
            time.sleep(2)
            generate()
            continue

        generate()
        try:
            stream = sock.makefile("r", encoding="utf-8", errors="ignore")
            for line in stream:
                event = line.split(">>", 1)[0].strip()
                if event in IMMEDIATE_EVENTS:
                    generate()
                elif event in RELEVANT_EVENTS:
                    schedule_generate()
        except (OSError, ValueError):
            pass
        finally:
            try:
                sock.close()
            except OSError:
                pass

        # Hyprland перезапустился — подождём и переподключимся.
        time.sleep(1)


def main():
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    WAYBAR_DIR.mkdir(parents=True, exist_ok=True)

    if "--once" in sys.argv[1:]:
        generate()
        return 0

    with open(LOCK_FILE, "w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return 0  # уже запущен

        # Сразу создаём файл, чтобы @import в style.css не ругался.
        if not OUT_FILE.exists():
            write_if_changed(
                "/* Сгенерировано ~/.config/waybar/scripts/workspace_apps.py — не редактировать вручную. */\n"
            )

        generate()
        watch()

    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(0)

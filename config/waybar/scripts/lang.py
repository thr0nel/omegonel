#!/usr/bin/env python3
"""Индикатор раскладки клавиатуры для Waybar: таблетка eng/rus.

Печатает JSON с полями text/class/tooltip (return-type: "json").
Класс совпадает с текстом: "eng" или "rus" — по нему style.css
выбирает цвет таблетки. При включённом Caps Lock текст становится
заглавными (ENG/RUS), размер и ширина таблетки не меняются;
рядом с eng/rus добавляется класс "caps".

Скрипт работает непрерывно и раз в 0.25 с читает активную раскладку
и состояние Caps Lock основной клавиатуры. Обновление печатается
только при изменении, поэтому таблетка мгновенно реагирует и на клик,
и на Alt+Shift, и на Caps Lock.

При каждом изменении состояние дублируется в
~/.cache/waybar/lang.json — его читает оверлей
~/.config/quickshell/desktop/langoverlay (таблетка поверх полноэкранных окон).

Аргумент toggle переключает раскладку (on-click в config.jsonc).

Раскладка читается через IPC-сокет Hyprland (без запуска hyprctl
на каждом шаге); если сокет недоступен — запасной путь через hyprctl.
"""
from __future__ import annotations

import json
import os
import socket
import subprocess
import sys
import time
from pathlib import Path

# 0.5 с достаточно, чтобы смена раскладки/Caps Lock ощущалась мгновенно,
# но вдвое снижает число пробуждений процесса (он висит в фоне всегда).
# На телефоне hyprland.lua выставляет OMEGONEL_LANG_POLL=1 — скрипт будит
# процессор вдвое реже, а задержка смены раскладки незаметна.
def _poll_interval() -> float:
    raw = os.environ.get("OMEGONEL_LANG_POLL", "")
    try:
        value = float(raw)
    except ValueError:
        return 0.5
    return value if 0.25 <= value <= 10 else 0.5


POLL_INTERVAL = _poll_interval()  # секунд между проверками раскладки

# Состояние для оверлея поверх полноэкранных окон.
STATE_FILE = (
    Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    / "waybar"
    / "lang.json"
)

# Код раскладки -> подпись на таблетке. Для остальных языков
# показываем код заглавными (например, DE).
LABELS = {
    "us": "eng",
    "gb": "eng",
    "ru": "rus",
    "ua": "ukr",
    "by": "bel",
    "kz": "kaz",
    "de": "deu",
    "fr": "fra",
    "es": "esp",
    "latam": "lat",
    "it": "ita",
    "pt": "por",
    "pl": "pol",
    "cz": "cze",
    "sk": "slk",
    "hu": "hun",
    "ro": "ron",
    "bg": "bul",
    "sr": "srp",
    "gr": "gre",
    "tr": "tur",
    "nl": "nld",
    "se": "swe",
    "no": "nor",
    "dk": "dan",
    "fi": "fin",
    "ee": "est",
    "lv": "lav",
    "lt": "lit",
    "il": "heb",
    "ge": "geo",
    "am": "arm",
    "jp": "jpn",
    "kr": "kor",
    "cn": "chi",
    "in": "ind",
    "th": "tha",
    "vn": "vie",
    "ar": "ara",
    "ir": "fas",
}

# Имена keymap из Hyprland -> код раскладки (запасной путь).
KEYMAP_CODES = {
    "english (us)": "us",
    "english (uk)": "gb",
    "russian": "ru",
    "ukrainian": "ua",
    "belarusian": "by",
    "kazakh": "kz",
    "german": "de",
    "french": "fr",
    "spanish": "es",
    "italian": "it",
    "portuguese": "pt",
    "polish": "pl",
    "czech": "cz",
    "slovak": "sk",
    "hungarian": "hu",
    "romanian": "ro",
    "bulgarian": "bg",
    "serbian": "sr",
    "greek": "gr",
    "turkish": "tr",
    "dutch": "nl",
    "swedish": "se",
    "norwegian": "no",
    "danish": "dk",
    "finnish": "fi",
    "estonian": "ee",
    "latvian": "lv",
    "lithuanian": "lt",
    "hebrew": "il",
    "georgian": "ge",
    "armenian": "am",
    "japanese": "jp",
    "korean": "kr",
    "chinese": "cn",
    "indian": "in",
    "thai": "th",
    "vietnamese": "vn",
    "arabic": "ar",
    "persian": "ir",
}


def hypr_socket_path() -> Path | None:
    """Путь к IPC-сокету текущего экземпляра Hyprland.

    При старте сессии Waybar может унаследовать пустой или устаревший
    HYPRLAND_INSTANCE_SIGNATURE (например, после перезапуска Hyprland).
    Поэтому, если по переменной сокета нет, ищем самый свежий сокет в
    стандартных каталогах. Иначе индикатор раскладки «замирает» до
    перезапуска Waybar.
    """
    runtime = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")
    bases = [runtime / "hypr", Path("/tmp/hypr")]

    sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")
    if sig:
        candidates = [
            runtime / "hypr" / sig / ".socket.sock",  # новые версии
            Path("/tmp/hypr") / sig / ".socket.sock",  # старые версии
        ]
        for path in candidates:
            if path.exists():
                return path

    # Переменная пустая/устаревшая — ищем самый свежий сокет.
    candidates = []
    for base in bases:
        try:
            sockets = sorted(
                base.glob("*/.socket.sock"),
                key=lambda path: path.stat().st_mtime,
                reverse=True,
            )
        except OSError:
            continue
        candidates.extend(sockets)

    for path in candidates:
        if path.exists():
            return path
    return None


def hypr_env() -> dict[str, str]:
    """Окружение для hyprctl: подставляем сигнатуру найденного сокета."""
    env = os.environ.copy()
    path = hypr_socket_path()
    if path is not None:
        env["HYPRLAND_INSTANCE_SIGNATURE"] = path.parent.name
    return env


def hypr_request(command: str) -> str | None:
    """Запрос к сокету Hyprland; None, если сокет недоступен."""
    path = hypr_socket_path()
    if path is None:
        return None

    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
            sock.settimeout(0.5)
            sock.connect(str(path))
            sock.sendall(command.encode())
            chunks: list[bytes] = []
            while True:
                chunk = sock.recv(65536)
                if not chunk:
                    break
                chunks.append(chunk)
    except OSError:
        return None

    return b"".join(chunks).decode(errors="replace")


def hypr_devices() -> dict | None:
    """Список устройств Hyprland в виде dict."""
    raw = hypr_request("j/devices")
    if raw is None:
        # Запасной путь: обычный вызов hyprctl.
        try:
            result = subprocess.run(
                ["hyprctl", "devices", "-j"],
                capture_output=True, text=True, timeout=1, env=hypr_env(),
            )
        except (OSError, subprocess.SubprocessError):
            return None
        raw = result.stdout

    try:
        return json.loads(raw)
    except (TypeError, json.JSONDecodeError):
        return None


def normalize_code(code: str) -> str:
    """'us', 'ru', 'us-intl' -> 'us', 'ru', 'us'."""
    return code.strip().split("-")[0].split("_")[0].lower()


def is_pseudo_keyboard(name: str) -> bool:
    """Служебные «клавиатуры»: кнопки питания, HDMI-CEC, мультимедиа-клавиши.

    У них тоже есть раскладка, но печатать на них нельзя. После
    `hyprctl switchxkblayout all next` Hyprland делает main-устройством
    именно такое, поэтому на флаг main надейся, но проверяй.
    """
    name = name.lower()
    if name.startswith("power-button") or name.startswith("video-bus"):
        return True
    return name.endswith("-consumer-control") or name.endswith("-system-control")


def find_keyboard(devices: dict, cached_name: str | None = None) -> dict | None:
    """Выбрать настоящую клавиатуру, на которой печатает пользователь."""
    keyboards = devices.get("keyboards") or []
    if not keyboards:
        return None

    by_name = {kb.get("name"): kb for kb in keyboards}

    # Главную клавиатуру проверяем ПЕРВОЙ и каждый раз заново. В Hyprland
    # флаг main может переехать на другое устройство уже после старта
    # сессии (USB-клавиатура определяется позже). Если закешировать
    # случайное устройство, индикатор навсегда замирает на его раскладке —
    # именно это происходило после перезагрузки до перезапуска Waybar.
    main = next((kb for kb in keyboards if kb.get("main")), None)
    if main is not None and not is_pseudo_keyboard(main.get("name") or ""):
        return main

    # main — служебное устройство (кнопка питания, HDMI-CEC, мультимедиа).
    # Тогда держимся за уже выбранную настоящую клавиатуру.
    if cached_name and cached_name in by_name:
        cached = by_name[cached_name]
        if not is_pseudo_keyboard(cached.get("name") or ""):
            return cached

    for keyboard in keyboards:
        name = keyboard.get("name") or ""
        if not is_pseudo_keyboard(name) and keyboard.get("layout"):
            return keyboard

    return main or keyboards[0]


def current_layout_code(devices: dict, keyboard: dict | None) -> str | None:
    """Код активной раскладки клавиатуры ('us', 'ru', ...)."""
    if keyboard is None:
        return None

    layouts = [
        normalize_code(part)
        for part in (keyboard.get("layout") or "").split(",")
        if part.strip()
    ]
    index = keyboard.get("active_layout_index")

    if layouts and isinstance(index, int) and 0 <= index < len(layouts):
        return layouts[index]

    # Совсем старый Hyprland: определяем по имени keymap.
    keymap = (keyboard.get("active_keymap") or "").strip()
    if keymap:
        return KEYMAP_CODES.get(keymap.lower(), normalize_code(keymap))

    return layouts[0] if layouts else None


def label_for(code: str) -> str:
    return LABELS.get(code, code.upper())


def caps_lock_on(keyboard: dict | None) -> bool:
    """Включён ли Caps Lock на выбранной клавиатуре.

    Hyprland отдаёт это поле как "capsLock" (в старых сборках — "caps_lock").
    Если поля нет, считаем, что Caps Lock выключен.
    """
    if not keyboard:
        return False
    return bool(keyboard.get("capsLock", keyboard.get("caps_lock", False)))


def write_state(label: str, caps: bool) -> None:
    """Дублирует состояние в файл для Quickshell-оверлея.

    Ошибки записи не критичны: Waybar продолжит работать без оверлея.
    """
    try:
        STATE_FILE.parent.mkdir(parents=True, exist_ok=True)
        STATE_FILE.write_text(
            json.dumps({"label": label, "caps": caps}),
            encoding="utf-8",
        )
    except OSError:
        pass


def emit(code: str, caps: bool = False) -> None:
    label = label_for(code)
    text = label.upper() if caps else label
    tooltip = f"Раскладка: {label}"
    if caps:
        tooltip += "\nCaps Lock включён"
    print(json.dumps({
        "text": text,
        # Waybar 0.15 принимает список классов: цвет (eng/rus) + caps.
        "class": [label, "caps"] if caps else [label],
        "tooltip": tooltip + "\nЛКМ — переключить",
    }, ensure_ascii=False), flush=True)
    write_state(label, caps)


def toggle_layout(device_name: str | None) -> None:
    """Переключить раскладку на следующую.

    Переключаем только свою клавиатуру: `all next` в Hyprland 0.56
    перекидывает main на псевдоустройства и рассинхронизирует раскладки.
    Через IPC-сокет dispatch в 0.56 идёт в Lua-парсер, поэтому здесь
    надёжнее обычный hyprctl.
    """
    target = device_name or "all"
    subprocess.run(
        ["hyprctl", "switchxkblayout", target, "next"],
        capture_output=True, timeout=2, env=hypr_env(),
    )


def main() -> int:
    if len(sys.argv) > 1 and sys.argv[1] == "toggle":
        data = hypr_devices() or {}
        keyboard = find_keyboard(data)
        device_name = (keyboard or {}).get("name")
        toggle_layout(device_name)
        # Даём Hyprland применить раскладку, чтобы сразу показать новое значение.
        time.sleep(0.2)
        data = hypr_devices() or {}
        keyboard = find_keyboard(data, device_name)
        code = current_layout_code(data, keyboard)
        if code:
            emit(code, caps_lock_on(keyboard))
        return 0

    cached_name: str | None = None
    last_state: tuple[str, bool] | None = None
    while True:
        try:
            data = hypr_devices()
            if data:
                keyboard = find_keyboard(data, cached_name)
                if keyboard is not None:
                    cached_name = keyboard.get("name")
                code = current_layout_code(data, keyboard)
                state = (code, caps_lock_on(keyboard)) if code else None
                if state is not None and state != last_state:
                    emit(*state)
                    last_state = state
        except Exception:
            # Молча переживаем перезапуск Hyprland/waybar: скрипт не должен падать.
            pass
        time.sleep(POLL_INTERVAL)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(0)

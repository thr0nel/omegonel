#!/usr/bin/env python3
"""Генератор тем Waybar, foot, kitty, starship, cava, fastfetch и dunst.

Читает ~/.config/waybar/theme.jsonc и пишет:
    ~/.config/waybar/theme.css   — цвета Waybar
    ~/.config/foot/theme.ini     — цвета [colors-dark] для foot
    ~/.config/kitty/theme.conf   — те же цвета для kitty
    ~/.config/nvim/lua/config/wallpaper.lua — палитра tokyonight для Neovim
    ~/.config/starship.toml      — блок [palettes.theming] для промта
    ~/.config/cava/config        — блок theming в секции [color]
    ~/.config/fastfetch/config.jsonc — из config.template.jsonc + цвета темы
    ~/.config/dunst/dunstrc.d/99-theming.conf — акценты dunst (резерв)
    ~/.config/quickshell/desktop/notificationpanel/Theme.qml — цвета панели уведомлений
    ~/.config/quickshell/desktop/sysinfooverlay/Theme.qml — цвета раскрытой таблетки нагрузки
    ~/.config/quickshell/desktop/langoverlay/Theme.qml — цвета таблетки раскладки поверх фуллскрина
    ~/.config/quickshell/desktop/musiclyrics/Theme.qml — цвета плашки субтитров

Если в theme.jsonc включён режим "wallpaper": { "enabled": true },
палитры всех приложений вычисляются из текущих обоев.

Использование:
    theme.py                 пересобрать темы из статичной палитры
    theme.py --reload        пересобрать и применить (Waybar, открытый foot/kitty,
                             тема Neovim обновится при возврате фокуса в окно)
    theme.py --wallpaper FILE  использовать указанные обои (для хуков)
    theme.py --if-enabled    тихо выйти, если режим обоев выключен
    theme.py --print         напечатать CSS Waybar, не записывая файлы
    theme.py --accent-mode {dual|single|toggle}
                             переключить режим акцентов в theme.jsonc
                             (dual — основной + второй цвет, single — только основной)
"""

from __future__ import annotations

import argparse
import json
import os
import re
import signal
import subprocess
import sys
import tempfile
from colorsys import hls_to_rgb, rgb_to_hls
from pathlib import Path

WAYBAR_DIR = Path(__file__).resolve().parent.parent
CONFIG = WAYBAR_DIR / "theme.jsonc"
OUTPUT = WAYBAR_DIR / "theme.css"
FOOT_OUTPUT = Path.home() / ".config/foot/theme.ini"
KITTY_THEME = Path.home() / ".config/kitty/theme.conf"
NVIM_THEME = Path.home() / ".config/nvim/lua/config/wallpaper.lua"
STARSHIP_CONFIG = Path.home() / ".config/starship.toml"
CAVA_CONFIG = Path.home() / ".config/cava/config"
CAVA_BEGIN = "# >>> theming (managed by ~/.config/waybar/scripts/theme.py) >>>"
CAVA_END = "# <<< theming <<<"
FASTFETCH_TEMPLATE = Path.home() / ".config/fastfetch/config.template.jsonc"
FASTFETCH_CONFIG = Path.home() / ".config/fastfetch/config.jsonc"
FASTFETCH_ICON = Path.home() / ".config/fastfetch/icon.png"
DUNST_DROPIN = Path.home() / ".config/dunst/dunstrc.d/99-theming.conf"
QML_THEME = Path.home() / ".config/quickshell/desktop/notificationpanel/Theme.qml"
QS_SYSINFO_THEME = Path.home() / ".config/quickshell/desktop/sysinfooverlay/Theme.qml"
QS_LANG_THEME = Path.home() / ".config/quickshell/desktop/langoverlay/Theme.qml"
QS_LYRICS_THEME = Path.home() / ".config/quickshell/desktop/musiclyrics/Theme.qml"
STATE_FILE = Path.home() / ".cache/quickshell/hyprquickpaper/last_wallpaper"

STARSHIP_BEGIN = "# >>> theming (managed by ~/.config/waybar/scripts/theme.py) >>>"
STARSHIP_END = "# <<< theming <<<"

DUNST_BEGIN = "# >>> theming (managed by ~/.config/waybar/scripts/theme.py) >>>"
DUNST_END = "# <<< theming <<<"


# --------------------------------------------------------------------------
# JSONC
# --------------------------------------------------------------------------
def strip_jsonc(text: str) -> str:
    """Убирает // и /* */ комментарии, не трогая строки, и висячие запятые."""
    out: list[str] = []
    i, n = 0, len(text)
    in_string = False
    escaped = False

    while i < n:
        ch = text[i]
        nxt = text[i + 1] if i + 1 < n else ""

        if in_string:
            out.append(ch)
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_string = False
            i += 1
            continue

        if ch == '"':
            in_string = True
            out.append(ch)
            i += 1
            continue

        if ch == "/" and nxt == "/":
            while i < n and text[i] != "\n":
                i += 1
            continue

        if ch == "/" and nxt == "*":
            i += 2
            while i + 1 < n and not (text[i] == "*" and text[i + 1] == "/"):
                i += 1
            i += 2
            continue

        out.append(ch)
        i += 1

    cleaned = "".join(out)
    # висячие запятые перед } или ]
    cleaned = re.sub(r",(\s*[}\]])", r"\1", cleaned)
    return cleaned


def load_config() -> dict:
    return json.loads(strip_jsonc(CONFIG.read_text(encoding="utf-8")))


# --------------------------------------------------------------------------
# Цветовые утилиты
# --------------------------------------------------------------------------
def parse_hex(color: str) -> tuple[float, float, float] | None:
    color = color.strip()
    m = re.fullmatch(r"#([0-9a-fA-F]{6})", color)
    if not m:
        m = re.fullmatch(r"#([0-9a-fA-F]{3})", color)
        if not m:
            return None
        raw = m.group(1)
        rgb = [int(c * 2, 16) for c in raw]
    else:
        raw = m.group(1)
        rgb = [int(raw[i : i + 2], 16) for i in (0, 2, 4)]
    return tuple(c / 255 for c in rgb)


def to_hex(rgb: tuple[float, float, float]) -> str:
    return "#{:02x}{:02x}{:02x}".format(*(round(max(0, min(1, c)) * 255) for c in rgb))


def to_rgba(color: str, alpha: float) -> str:
    rgb = parse_hex(color)
    if rgb is None:
        return color
    r, g, b = (round(c * 255) for c in rgb)
    return f"rgba({r}, {g}, {b}, {alpha:g})"


def luminance(rgb: tuple[float, float, float]) -> float:
    def channel(c: float) -> float:
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

    r, g, b = (channel(c) for c in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast_fg(bg_hex: str, light: str = "#ffffff", dark: str = "#14201b") -> str:
    rgb = parse_hex(bg_hex)
    if rgb is None:
        return light
    if luminance(rgb) <= 0.45:
        return light
    # На сером фоне «фирменный» тёмно-зелёный текст читался бы как примесь
    # цвета, поэтому для нейтральных акцентов берём чистый тёмный.
    _, _, sat = rgb_to_hls(*rgb)
    return "#141414" if sat < 0.05 else dark


def hue_distance(a: float, b: float) -> float:
    diff = abs(a - b) % 360
    return min(diff, 360 - diff)


def is_neutral(*colors: str) -> bool:
    """Все цвета — оттенки серого (монохромные акценты из обоев)."""
    for color in colors:
        _, sat, _ = hex_hsl(color)
        if sat >= 0.05:
            return False
    return True


def accent_sat(sat: float, low: float, high: float) -> float:
    """Зажать насыщенность акцента, но не «раскрашивать» серые обои."""
    if sat < 0.05:
        return 0.0
    return max(low, min(high, sat))


def hsl_hex(hue: float, sat: float, light: float) -> str:
    """HSL (0..360, 0..1, 0..1) -> '#rrggbb'."""
    hue = hue % 360
    sat = max(0.0, min(1.0, sat))
    light = max(0.0, min(1.0, light))
    return to_hex(hls_to_rgb(hue / 360, light, sat))


def hex_hsl(color: str) -> tuple[float, float, float]:
    rgb = parse_hex(color)
    if rgb is None:
        return 0.0, 0.0, 0.5
    h, l, s = rgb_to_hls(*rgb)
    return h * 360, s, l


# --------------------------------------------------------------------------
# Извлечение палитры из обоев
# --------------------------------------------------------------------------
FRAME_RE = re.compile(r"^\s*(\d+):.*?#([0-9A-Fa-f]{6})")


def imagemagick_bin() -> str | None:
    for name in ("magick", "convert"):
        if subprocess.run(["sh", "-c", f"command -v {name}"], capture_output=True).returncode == 0:
            return name
    return None


def image_for_palette(path: Path) -> Path | None:
    """Для видео извлекает кадр, для картинки возвращает её же."""
    video = {".mp4", ".webm", ".mkv", ".mov", ".m4v", ".gif"}
    if path.suffix.lower() not in video:
        return path if path.is_file() else None

    ffmpeg = subprocess.run(["sh", "-c", "command -v ffmpeg"], capture_output=True, text=True).stdout.strip()
    if not ffmpeg:
        return None

    frame = Path(tempfile.gettempdir()) / "waybar-theme-frame.png"
    run = subprocess.run(
        [ffmpeg, "-y", "-loglevel", "error", "-ss", "1", "-i", str(path), "-frames:v", "1", str(frame)],
        capture_output=True,
    )
    return frame if run.returncode == 0 else None


def wallpaper_path(explicit: str | None) -> Path | None:
    if explicit:
        candidate = Path(explicit).expanduser()
        return candidate if candidate.is_file() else None

    # 1. состояние hyprquickpaper
    try:
        line = STATE_FILE.read_text(encoding="utf-8").splitlines()[0].strip()
        if line and Path(line).is_file():
            return Path(line)
    except (OSError, IndexError):
        pass

    # 2. текущие обои у awww
    try:
        res = subprocess.run(["awww", "query"], capture_output=True, text=True, timeout=3)
        for match in re.findall(r"currently displaying: (?:image|video):\s*(\S+)", res.stdout):
            if Path(match).is_file():
                return Path(match)
    except (OSError, subprocess.SubprocessError):
        pass

    return None


def histogram(path: Path, count: int) -> list[tuple[int, tuple[float, float, float]]]:
    magick = imagemagick_bin()
    if not magick:
        return []

    cmd = [magick, str(path)]
    cmd += ["-resize", "20%", "-colors", str(count), "-depth", "8", "-format", "%c", "histogram:info:-"]

    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=15)
    except (OSError, subprocess.SubprocessError):
        return []
    if res.returncode != 0:
        return []

    colors: list[tuple[int, tuple[float, float, float]]] = []
    for line in res.stdout.splitlines():
        m = FRAME_RE.match(line)
        if not m:
            continue
        rgb = parse_hex("#" + m.group(2))
        if rgb is not None:
            colors.append((int(m.group(1)), rgb))
    return colors


def pick_accents(hist: list[tuple[int, tuple[float, float, float]]], cfg: dict) -> tuple[str, str] | None:
    if not hist:
        return None

    min_sat = float(cfg.get("min_source_saturation", 0.22))
    min_accent_sat = float(cfg.get("min_accent_saturation", 0.45))
    max_accent_sat = float(cfg.get("max_accent_saturation", 0.85))
    lightness = float(cfg.get("accent_lightness", 0.78))
    separation = float(cfg.get("hue_separation", 40))

    candidates: list[tuple[float, float, float, float, int]] = []
    for count, rgb in hist:
        h, l, s = rgb_to_hls(*rgb)
        hue = h * 360
        # Отбрасываем почти чёрное/белое и серое.
        if s < min_sat or not (0.12 <= l <= 0.88):
            continue
        score = (count ** 0.5) * (0.35 + s)
        candidates.append((score, hue, s, l, count))

    if not candidates:
        return None

    candidates.sort(key=lambda item: item[0], reverse=True)
    primary = candidates[0]

    def normalize(hue: float, sat: float) -> str:
        sat = max(min_accent_sat, min(max_accent_sat, sat))
        return to_hex(hls_to_rgb((hue % 360) / 360, lightness, sat))

    secondary = None
    for item in candidates[1:]:
        if hue_distance(item[1], primary[1]) >= separation:
            secondary = item
            break

    if secondary is None:
        # Резерв: сдвигаем оттенок, чтобы вторая таблетка отличалась.
        secondary_hue = (primary[1] + 150) % 360
        secondary_sat = primary[2]
    else:
        secondary_hue, secondary_sat = secondary[1], secondary[2]

    return normalize(primary[1], primary[2]), normalize(secondary_hue, secondary_sat)


def monochrome_accents(hist: list[tuple[int, tuple[float, float, float]]],
                       cfg: dict) -> tuple[str, str] | None:
    """Пара нейтральных акцентов для монохромных обоев.

    В чёрно-белой картинке нет насыщенных цветов, и раньше бар падал в
    статичную бирюзово-синюю тему — именно она «разбавляла» монохром.
    Здесь акценты остаются серыми: их светлота подбирается под фон, чтобы
    таблетки не сливались с обоями.
    """
    if not hist:
        return None

    total = sum(count for count, _ in hist) or 1
    mean_l = sum(count * rgb_to_hls(*rgb)[1] for count, rgb in hist) / total

    light = float(cfg.get("monochrome_lightness", 0.88))
    light = max(0.78, min(0.96, light))
    step = float(cfg.get("monochrome_step", 0.16))
    step = max(0.08, min(0.30, step))

    if mean_l < 0.68:
        # Обои тёмные (или средние) — светлые таблетки.
        primary_l = light
        secondary_l = light - step
    else:
        # Обои светлые — тёмные таблетки, иначе белые слились бы с фоном.
        primary_l = 1.0 - light
        secondary_l = primary_l + step

    return (
        to_hex(hls_to_rgb(0.0, primary_l, 0.0)),
        to_hex(hls_to_rgb(0.0, secondary_l, 0.0)),
    )


# --------------------------------------------------------------------------
# Терминал foot
# --------------------------------------------------------------------------
# Роли ANSI -> эталонный оттенок, к которому подбирается цвет из обоев.
ANSI_HUES = {
    1: 5,    # red
    2: 115,  # green
    3: 45,   # yellow
    4: 215,  # blue
    5: 300,  # magenta
    6: 175,  # cyan
}


def foot_ansi_hues(hist: list[tuple[int, tuple[float, float, float]]],
                   base_sat: float) -> dict[int, tuple[float, float]]:
    """Оттенки ANSI: роль важнее точного совпадения, поэтому берём цвет
    обоев только если он рядом с целевым оттенком и не дублирует слот."""
    result: dict[int, tuple[float, float]] = {}
    used: list[float] = []

    for index, target in ANSI_HUES.items():
        best: tuple[float, float] | None = None
        best_distance = 1e9
        for _, rgb in hist:
            h, l, s = rgb_to_hls(*rgb)
            hue = h * 360
            if s < 0.18 or not (0.12 <= l <= 0.90):
                continue
            distance = hue_distance(hue, target)
            if distance > 30:
                continue
            if any(hue_distance(hue, other) < 30 for other in used):
                continue
            if distance < best_distance:
                best_distance = distance
                best = (hue, max(0.40, min(0.85, s)))
        if best is not None:
            result[index] = best
            used.append(best[0])
        else:
            result[index] = (target, base_sat)
            used.append(target)

    return result


def foot_wallpaper_dark(primary: str, secondary: str,
                        hist: list[tuple[int, tuple[float, float, float]]]) -> dict[str, str]:
    """Строит [colors-dark] для foot из палитры обоев."""
    ph, ps, _ = hex_hsl(primary)
    sh, ss, _ = hex_hsl(secondary)
    hue = ph
    base_sat = max(0.45, min(0.85, ps))
    neutral = is_neutral(primary, secondary)

    def foot(color: str) -> str:
        return color.lstrip("#")

    def tone(sat: float, light: float) -> str:
        """Нейтральные обои не должны получать цветной оттенок фона."""
        return foot(hsl_hex(hue, 0.0 if neutral else sat, light))

    background = tone(max(0.12, min(0.30, ps * 0.35)), 0.10)
    foreground = tone(0.10, 0.86)
    surface = tone(0.16, 0.27)

    dark: dict[str, str] = {
        "cursor": f"{background} {foreground}",
        "foreground": foreground,
        "background": background,
        "regular0": tone(0.10, 0.29),
        "regular7": tone(0.08, 0.72),
        "bright0": tone(0.09, 0.43),
        "bright7": tone(0.06, 0.92),
    }

    hues = foot_ansi_hues(hist, base_sat)

    # Второй акцент обоев стараемся показать в ближайшем слоте,
    # если он не конфликтует с соседними ролями.
    if hue_distance(sh, ph) >= 40:
        slot = min(ANSI_HUES, key=lambda i: hue_distance(ANSI_HUES[i], sh))
        if all(hue_distance(sh, h) > 30 for i, (h, _) in hues.items() if i != slot):
            hues[slot] = (sh, max(0.40, min(0.85, ss)))

    for index, (slot_hue, slot_sat) in hues.items():
        dark[f"regular{index}"] = foot(hsl_hex(slot_hue, slot_sat, 0.70))
        dark[f"bright{index}"] = foot(hsl_hex(slot_hue, slot_sat, 0.82))

    dark["16"] = foot(hsl_hex(30, base_sat * 0.9, 0.72))
    dark["17"] = foot(hsl_hex(340, base_sat * 0.55, 0.84))

    dark["selection-foreground"] = foreground
    dark["selection-background"] = surface
    dark["search-box-no-match"] = f"{background} {dark['regular1']}"
    dark["search-box-match"] = f"{foreground} {surface}"
    dark["jump-labels"] = f"{background} {dark['16']}"
    dark["urls"] = dark["regular4"]

    return dark


def render_foot(cfg: dict, dark_override: dict[str, str] | None) -> str:
    foot_cfg = cfg.get("foot", {}) or {}
    dark = dict(foot_cfg.get("dark", {}) or {})
    if dark_override:
        dark.update(dark_override)

    lines = [
        "# Сгенерировано ~/.config/waybar/scripts/theme.py — не редактировать вручную.",
        "# Источник: ~/.config/waybar/theme.jsonc",
        "",
        "[colors-dark]",
    ]
    alpha = foot_cfg.get("alpha")
    if alpha:
        lines.append(f"alpha={alpha}")
    lines.extend(f"{key}={value}" for key, value in dark.items())
    return "\n".join(lines).rstrip() + "\n"


def render_kitty(cfg: dict, dark_override: dict[str, str] | None) -> str:
    """Тот же набор цветов, что и для foot, но в формате kitty."""
    foot_cfg = cfg.get("foot", {}) or {}
    dark = dict(foot_cfg.get("dark", {}) or {})
    if dark_override:
        dark.update(dark_override)

    def color(key: str) -> str | None:
        value = (dark.get(key) or "").strip().lstrip("#")
        if not re.fullmatch(r"[0-9a-fA-F]{6}", value):
            return None
        return f"#{value.lower()}"

    lines = [
        "# Сгенерировано ~/.config/waybar/scripts/theme.py — не редактировать вручную.",
        "# Источник: ~/.config/waybar/theme.jsonc (те же цвета, что в foot/theme.ini)",
        "",
    ]

    alpha = foot_cfg.get("alpha")
    if alpha:
        lines.append(f"background_opacity {alpha}")
        lines.append("")

    cursor = (dark.get("cursor") or "").split()
    # foot: cursor=<цвет текста под курсором> <цвет курсора>
    if len(cursor) >= 2:
        text = f"#{cursor[0].lstrip('#').lower()}"
        block = f"#{cursor[1].lstrip('#').lower()}"
        if re.fullmatch(r"#[0-9a-f]{6}", text):
            lines.append(f"cursor_text_color {text}")
        if re.fullmatch(r"#[0-9a-f]{6}", block):
            lines.append(f"cursor {block}")

    mapping = {
        "foreground": "foreground",
        "background": "background",
        "selection-foreground": "selection_foreground",
        "selection-background": "selection_background",
        "urls": "url_color",
    }
    for source, target in mapping.items():
        if value := color(source):
            lines.append(f"{target} {value}")

    lines.append("")
    for index in range(8):
        if value := color(f"regular{index}"):
            lines.append(f"color{index} {value}")
    for index in range(8):
        if value := color(f"bright{index}"):
            lines.append(f"color{index + 8} {value}")
    if value := color("16"):
        lines.append(f"color16 {value}")
    if value := color("17"):
        lines.append(f"color17 {value}")

    return "\n".join(lines).rstrip() + "\n"


# --------------------------------------------------------------------------
# Neovim: tokyonight поверх палитры foot
# --------------------------------------------------------------------------
def mix_color(a: str, b: str, amount: float) -> str:
    """Смешать два цвета: amount=0 — a, amount=1 — b."""
    ra, rb = parse_hex(a), parse_hex(b)
    if ra is None or rb is None:
        return a
    amount = max(0.0, min(1.0, amount))
    return to_hex(tuple(ra[i] + (rb[i] - ra[i]) * amount for i in range(3)))


def shift_light(color: str, amount: float) -> str:
    """Сдвинуть светлоту цвета, сохранив оттенок и насыщенность."""
    hue, sat, light = hex_hsl(color)
    return hsl_hex(hue, sat, max(0.0, min(1.0, light + amount)))


def nvim_palette(dark: dict[str, str]) -> dict[str, object]:
    """Палитра tokyonight из тех же цветов, что уходят в foot/kitty."""

    def hx(key: str, fallback: str = "888888") -> str:
        value = str(dark.get(key) or fallback).strip().lstrip("#")
        if not re.fullmatch(r"[0-9a-fA-F]{6}", value):
            value = fallback
        return f"#{value.lower()}"

    bg = hx("background", "1e1e2e")
    fg = hx("foreground", "cdd6f4")
    regular = {i: hx(f"regular{i}") for i in range(8)}
    bright = {i: hx(f"bright{i}", regular[i]) for i in range(8)}
    orange = hx("16", regular[3])
    pink = hx("17", regular[5])

    hue, sat, light = hex_hsl(bg)
    bg_dark = hsl_hex(hue, min(0.35, sat * 1.15), max(0.04, light - 0.035))
    bg_dark1 = hsl_hex(hue, min(0.35, sat * 1.15), max(0.02, light - 0.055))
    bg_highlight = hsl_hex(hue, min(0.30, sat * 1.20), min(0.35, light + 0.075))

    blue = regular[4]
    green = regular[2]
    red = regular[1]
    yellow = regular[3]
    magenta = regular[5]
    cyan = regular[6]

    return {
        "bg": bg,
        "bg_dark": bg_dark,
        "bg_dark1": bg_dark1,
        "bg_highlight": bg_highlight,
        "bg_popup": bg_dark,
        "bg_statusline": bg_dark,
        "bg_sidebar": bg,
        "bg_float": bg_dark,
        "bg_visual": mix_color(bg, blue, 0.28),
        "bg_search": mix_color(bg, blue, 0.45),
        "fg": fg,
        "fg_dark": regular[7],
        "fg_gutter": bright[0],
        "fg_sidebar": regular[7],
        "fg_float": fg,
        "comment": bright[0],
        "black": bg_dark1,
        "border": bg_dark1,
        "border_highlight": mix_color(bg, cyan, 0.75),
        "blue": blue,
        "blue0": shift_light(blue, -0.20),
        "blue1": shift_light(blue, 0.10),
        "blue2": cyan,
        "blue5": shift_light(cyan, 0.10),
        "blue7": shift_light(blue, -0.28),
        "cyan": cyan,
        "green": green,
        "green1": shift_light(cyan, 0.04),
        "green2": shift_light(cyan, -0.12),
        "magenta": magenta,
        "magenta2": pink,
        "orange": orange,
        "purple": pink,
        "red": red,
        "red1": shift_light(red, -0.15),
        "teal": cyan,
        "terminal_black": bright[0],
        "yellow": yellow,
        "error": shift_light(red, -0.15),
        "warning": yellow,
        "info": cyan,
        "hint": cyan,
        "todo": blue,
        "diff": {
            "add": mix_color(bg, green, 0.25),
            "delete": mix_color(bg, red, 0.25),
            "change": mix_color(bg, blue, 0.18),
            "text": blue,
        },
        "git": {
            "add": green,
            "change": blue,
            "delete": red,
            "ignore": bright[0],
        },
        "rainbow": [blue, yellow, green, cyan, magenta, pink, orange, red],
        "terminal": {
            "black": regular[0],
            "black_bright": bright[0],
            "red": regular[1],
            "red_bright": bright[1],
            "green": regular[2],
            "green_bright": bright[2],
            "yellow": regular[3],
            "yellow_bright": bright[3],
            "blue": regular[4],
            "blue_bright": bright[4],
            "magenta": regular[5],
            "magenta_bright": bright[5],
            "cyan": regular[6],
            "cyan_bright": bright[6],
            "white": regular[7],
            "white_bright": bright[7],
        },
    }


def lua_literal(value: object, indent: int = 1) -> str:
    """Простой сериализатор Python -> Lua для сгенерированного модуля."""
    pad = "  " * indent
    if isinstance(value, dict):
        lines = ["{"]
        for key, item in value.items():
            name = str(key)
            if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name):
                name = f"[{json.dumps(name)}]"
            lines.append(f"{pad}  {name} = {lua_literal(item, indent + 1)},")
        lines.append(f"{pad}}}")
        return "\n".join(lines)
    if isinstance(value, (list, tuple)):
        lines = ["{"]
        for item in value:
            lines.append(f"{pad}  {lua_literal(item, indent + 1)},")
        lines.append(f"{pad}}}")
        return "\n".join(lines)
    if isinstance(value, str):
        return json.dumps(value, ensure_ascii=False)
    return str(value)


def render_nvim(colors: dict, source_note: str) -> str:
    lines = [
        "-- Сгенерировано ~/.config/waybar/scripts/theme.py — не редактировать вручную.",
        f"-- Источник: {source_note}",
        "-- Правьте ~/.config/waybar/theme.jsonc и запускайте theme.py --reload.",
        "",
        "return {",
        f"  source = {json.dumps(source_note, ensure_ascii=False)},",
        f"  colors = {lua_literal(colors, 1)},",
        "}",
        "",
    ]
    return "\n".join(lines)


def descendant_pids(root: int) -> set[int]:
    """Все потомки процесса (foot запускает шелл на отдельном pty)."""
    result: set[int] = set()
    stack = [root]
    while stack:
        pid = stack.pop()
        if pid in result:
            continue
        result.add(pid)
        try:
            children = Path(f"/proc/{pid}/task/{pid}/children").read_text().split()
        except OSError:
            continue
        stack.extend(int(child) for child in children if child.isdigit())
    return result


def foot_ttys() -> list[str]:
    ttys: set[str] = set()
    for name in ("foot", "footclient"):
        try:
            res = subprocess.run(["pgrep", "-x", name], capture_output=True, text=True, timeout=3)
        except (OSError, subprocess.SubprocessError):
            continue
        for pid in res.stdout.split():
            if not pid.isdigit():
                continue
            for child in descendant_pids(int(pid)):
                try:
                    tty = os.readlink(f"/proc/{child}/fd/0")
                except OSError:
                    continue
                if tty.startswith("/dev/pts/"):
                    ttys.add(tty)
    return sorted(ttys)


def reload_foot(dark: dict[str, str]) -> None:
    """Меняет цвета уже открытых терминалов через OSC-последовательности."""
    if not dark:
        return

    def rgb(token: str) -> str | None:
        value = token.lstrip("#")
        if not re.fullmatch(r"[0-9a-fA-F]{6}", value):
            return None
        return f"rgb:{value[0:2]}/{value[2:4]}/{value[4:6]}"

    def osc(code: str, color: str) -> bytes:
        spec = rgb(color)
        return b"" if spec is None else f"\x1b]{code};{spec}\x1b\\".encode()

    sequence = b""
    palette = [dark.get("regular0"), dark.get("regular1"), dark.get("regular2"),
               dark.get("regular3"), dark.get("regular4"), dark.get("regular5"),
               dark.get("regular6"), dark.get("regular7"), dark.get("bright0"),
               dark.get("bright1"), dark.get("bright2"), dark.get("bright3"),
               dark.get("bright4"), dark.get("bright5"), dark.get("bright6"),
               dark.get("bright7"), dark.get("16"), dark.get("17")]
    for index, color in enumerate(palette):
        if color:
            sequence += osc(f"4;{index}", color)

    foreground = dark.get("foreground", "")
    background = dark.get("background", "")
    cursor = (dark.get("cursor", "").split() or [""])[-1]
    sequence += osc("10", foreground)
    sequence += osc("11", background)
    sequence += osc("12", cursor)

    for tty in foot_ttys():
        try:
            with open(tty, "wb", buffering=0) as stream:
                stream.write(sequence)
        except OSError:
            continue


def reload_kitty() -> None:
    """SIGUSR1 заставляет kitty перечитать конфиг и сгенерированную тему."""
    try:
        res = subprocess.run(["pgrep", "-x", "kitty"], capture_output=True, text=True, timeout=3)
    except (OSError, subprocess.SubprocessError):
        return
    for pid in res.stdout.split():
        if not pid.isdigit():
            continue
        try:
            os.kill(int(pid), signal.SIGUSR1)
        except OSError:
            continue


# --------------------------------------------------------------------------
# Промт starship
# --------------------------------------------------------------------------
def starship_wallpaper_colors(primary: str, secondary: str) -> dict[str, str]:
    sh, ss, _ = hex_hsl(secondary)
    sat = accent_sat(ss, 0.45, 0.85)
    return {
        "prompt": primary,
        "path": hsl_hex(sh, sat, 0.42),
        "error": hsl_hex(sh, sat, 0.50),
        "pill_bg": primary,
        "pill_fg": contrast_fg(primary),
    }


def update_starship(cfg: dict, override: dict[str, str] | None) -> None:
    """Обновляет блок [palettes.theming] в starship.toml."""
    starship_cfg = cfg.get("starship", {}) or {}
    name = starship_cfg.get("palette_name", "theming")
    colors = dict(starship_cfg.get("colors", {}) or {})
    if override:
        colors.update(override)

    block = "\n".join([
        STARSHIP_BEGIN,
        f"[palettes.{name}]",
        *(f'{key} = "{value}"' for key, value in colors.items()),
        STARSHIP_END,
    ])

    try:
        original = STARSHIP_CONFIG.read_text(encoding="utf-8")
    except OSError:
        original = ""

    text = original
    pattern = re.compile(re.escape(STARSHIP_BEGIN) + r".*?" + re.escape(STARSHIP_END), re.DOTALL)
    if pattern.search(text):
        text = pattern.sub(block, text)
    else:
        text = text.rstrip() + "\n\n" + block + "\n"

    palette_line = f'palette = "{name}"'
    if re.search(r'(?m)^palette\s*=', text):
        text = re.sub(r'(?m)^palette\s*=.*$', palette_line, text, count=1)
    else:
        text = palette_line + "\n" + text

    if text != original:
        STARSHIP_CONFIG.write_text(text, encoding="utf-8")


# --------------------------------------------------------------------------
# Cava
# --------------------------------------------------------------------------
def cava_wallpaper_gradient(primary: str, secondary: str) -> list[str]:
    """8 цветов градиента cava: тёмный верх -> светлый низ, оттенки из обоев."""
    ph, ps, _ = hex_hsl(primary)
    sh, ss, _ = hex_hsl(secondary)
    sat = accent_sat(max(ps, ss), 0.50, 0.85)
    delta = ((sh - ph + 180) % 360) - 180  # кратчайший путь по цветовому кругу

    colors: list[str] = []
    for index in range(8):
        t = index / 7
        hue = ph + delta * t
        light = 0.30 + 0.50 * t
        colors.append(hsl_hex(hue, sat, light))
    return colors


def render_cava(cfg: dict, override: list[str] | None) -> str:
    cava_cfg = cfg.get("cava", {}) or {}
    colors = override or list(cava_cfg.get("gradient_colors", []))
    gradient = 1 if cava_cfg.get("gradient", 1) else 0

    lines = [CAVA_BEGIN, f"gradient = {gradient}"]
    for index, color in enumerate(colors[:8], start=1):
        lines.append(f"gradient_color_{index} = '{color}'")
    lines.append(CAVA_END)
    return "\n".join(lines)


def update_cava(cfg: dict, override: list[str] | None) -> bool:
    """Обновляет управляемый блок цветов внутри секции [color]."""
    if not CAVA_CONFIG.exists():
        return False

    block = render_cava(cfg, override)
    original = CAVA_CONFIG.read_text(encoding="utf-8")
    text = original
    pattern = re.compile(re.escape(CAVA_BEGIN) + r".*?" + re.escape(CAVA_END), re.DOTALL)

    if pattern.search(text):
        text = pattern.sub(block, text)
    else:
        color_section = re.search(r"(?m)^\[color\]\s*$", text)
        if color_section:
            text = text[: color_section.end()] + "\n" + block + text[color_section.end():]
        else:
            text = text.rstrip() + "\n\n[color]\n" + block + "\n"

    if text != original:
        CAVA_CONFIG.write_text(text, encoding="utf-8")
    return True


def reload_cava() -> None:
    subprocess.run(["pkill", "-SIGUSR2", "-x", "cava"], capture_output=True)


# --------------------------------------------------------------------------
# Dunst (уведомления)
# --------------------------------------------------------------------------
def dunst_accents(cfg: dict, accents: tuple[str, str] | None) -> tuple[str, str]:
    """Акценты для рамки и полосы уведомлений.

    В режиме обоев берутся вычисленные цвета, иначе — статичные акценты
    из theme.jsonc (рабочие столы и громкость).
    """
    if accents:
        return accents

    colors = cfg.get("colors", {}) or {}
    primary = (colors.get("workspaces", {}) or {}).get("active_bg", "#7be9ca")
    secondary = (colors.get("audio", {}) or {}).get("bg", "#b4befe")

    if parse_hex(str(primary)) is None:
        primary = "#7be9ca"
    if parse_hex(str(secondary)) is None:
        secondary = "#b4befe"
    return str(primary), str(secondary)


def render_dunst(cfg: dict, accents: tuple[str, str] | None) -> tuple[str, str, str]:
    """Возвращает (текст drop-in, основной акцент, второй акцент)."""
    primary, secondary = dunst_accents(cfg, accents)
    critical = normalize_hex(
        ((cfg.get("colors", {}) or {}).get("temperature", {}) or {}).get("critical_fg"),
        "#ff5555",
    )

    lines = [
        "# Сгенерировано ~/.config/waybar/scripts/theme.py — не редактировать вручную.",
        "# Источник акцентов: "
        + ("текущие обои" if accents else "статичная тема из theme.jsonc"),
        "",
        DUNST_BEGIN,
        "[global]",
        f'    frame_color = "{primary}"',
        f'    separator_color = "{primary}"',
        f'    highlight = "{primary}, {secondary}"',
        "    progress_bar = true",
        "    progress_bar_height = 8",
        "    progress_bar_frame_width = 0",
        "    progress_bar_corner_radius = 4",
        "",
        "[urgency_low]",
        f'    frame_color = "{primary}"',
        f'    highlight = "{primary}, {secondary}"',
        "",
        "[urgency_normal]",
        f'    frame_color = "{primary}"',
        f'    highlight = "{primary}, {secondary}"',
        "",
        "[urgency_critical]",
        f'    frame_color = "{critical}"',
        f'    highlight = "{critical}, {secondary}"',
        DUNST_END,
    ]
    return "\n".join(lines) + "\n", primary, secondary


def update_dunst(cfg: dict, accents: tuple[str, str] | None) -> tuple[str, str]:
    """Пишет drop-in с акцентными цветами для dunst."""
    text, primary, secondary = render_dunst(cfg, accents)
    DUNST_DROPIN.parent.mkdir(parents=True, exist_ok=True)
    if not DUNST_DROPIN.exists() or DUNST_DROPIN.read_text(encoding="utf-8") != text:
        DUNST_DROPIN.write_text(text, encoding="utf-8")
    return primary, secondary


def reload_dunst() -> bool:
    """Перечитывает конфиг запущенного dunst (если он есть)."""
    if subprocess.run(["pgrep", "-x", "dunst"], capture_output=True).returncode != 0:
        return False
    try:
        res = subprocess.run(["dunstctl", "reload"], capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        return False
    return res.returncode == 0


# --------------------------------------------------------------------------
# Quickshell: уведомления и левая панель
# --------------------------------------------------------------------------
def render_qml_theme(cfg: dict, accents: tuple[str, str] | None) -> str:
    """QML-файл с акцентами для панели уведомлений Quickshell."""
    primary, secondary = dunst_accents(cfg, accents)
    critical = normalize_hex(
        ((cfg.get("colors", {}) or {}).get("temperature", {}) or {}).get("critical_fg"),
        "#ff5555",
    )

    def soft(color: str, alpha: str) -> str:
        """#rrggbb -> #aarrggbb (QML: сначала альфа)."""
        value = color.lstrip("#")
        if len(value) != 6:
            value = "ffffff"
        return f"#{alpha}{value}"

    return "\n".join([
        "// Сгенерировано ~/.config/waybar/scripts/theme.py — не редактировать вручную.",
        "// Источник акцентов: " + ("текущие обои" if accents else "статичная тема theme.jsonc"),
        "import QtQuick",
        "",
        "QtObject {",
        f'    readonly property color accent: "{primary}"',
        f'    readonly property color accent2: "{secondary}"',
        f'    readonly property color critical: "{critical}"',
        f'    readonly property color accentSoft: "{soft(primary, "33")}"',
        f'    readonly property color accentBorder: "{soft(primary, "88")}"',
        '    readonly property color bg: "#2f2f2f"',
        '    readonly property color surface: "#3a3a3a"',
        '    readonly property color surfaceHover: "#474747"',
        '    readonly property color fg: "#f2f2f2"',
        '    readonly property color muted: "#a0a0a0"',
        '    readonly property color track: "#1fffffff"',
        '    readonly property color border: "#26ffffff"',
        "}",
        "",
    ])


def update_qml_theme(cfg: dict, accents: tuple[str, str] | None) -> bool:
    """Пишет Theme.qml для Quickshell-панели уведомлений."""
    text = render_qml_theme(cfg, accents)
    QML_THEME.parent.mkdir(parents=True, exist_ok=True)
    if not QML_THEME.exists() or QML_THEME.read_text(encoding="utf-8") != text:
        QML_THEME.write_text(text, encoding="utf-8")
    return True


def qml_color(value: object, fallback: str) -> str:
    """CSS-цвет (#rrggbb / rgba(...)) -> QML-формат #aarrggbb."""
    if not isinstance(value, str):
        return fallback
    value = value.strip()

    m = re.fullmatch(
        r"rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*(?:,\s*([0-9.]+)\s*)?\)",
        value,
    )
    if m:
        r, g, b = (int(m.group(i)) for i in (1, 2, 3))
        alpha = float(m.group(4)) if m.group(4) is not None else 1.0
        alpha_byte = round(max(0.0, min(1.0, alpha)) * 255)
        return f"#{alpha_byte:02x}{r:02x}{g:02x}{b:02x}"

    if re.fullmatch(r"#[0-9a-fA-F]{6}", value):
        return "#ff" + value.lstrip("#")
    if re.fullmatch(r"#[0-9a-fA-F]{8}", value):
        return value
    return fallback


def render_sysinfo_overlay_theme(colors: dict) -> str:
    """QML-файл с цветами раскрытой таблетки нагрузки для оверлея."""
    sysinfo = colors.get("sysinfo", {}) or {}
    return "\n".join([
        "// Сгенерировано ~/.config/waybar/scripts/theme.py — не редактировать вручную.",
        "// Цвета раскрытой таблетки нагрузки (Waybar → theme.jsonc → colors.sysinfo)",
        "import QtQuick",
        "",
        "QtObject {",
        f'    readonly property color bg: "{qml_color(sysinfo.get("full_bg"), "#8c141414")}"',
        f'    readonly property color fg: "{qml_color(sysinfo.get("full_fg"), "#ffffffff")}"',
        f'    readonly property color cpuBorder: "{qml_color(sysinfo.get("cpu_border"), "#99b0e0ae")}"',
        f'    readonly property color gpuBorder: "{qml_color(sysinfo.get("gpu_border"), "#99c5aee0")}"',
        "}",
        "",
    ])


def update_sysinfo_overlay_theme(colors: dict) -> bool:
    """Пишет Theme.qml для оверлея раскрытой таблетки нагрузки."""
    text = render_sysinfo_overlay_theme(colors)
    QS_SYSINFO_THEME.parent.mkdir(parents=True, exist_ok=True)
    if not QS_SYSINFO_THEME.exists() or QS_SYSINFO_THEME.read_text(encoding="utf-8") != text:
        QS_SYSINFO_THEME.write_text(text, encoding="utf-8")
    return True


def render_lang_overlay_theme(colors: dict) -> str:
    """QML-файл с цветами таблетки раскладки для оверлея поверх фуллскрина."""
    lang = colors.get("lang", {}) or {}
    return "\n".join([
        "// Сгенерировано ~/.config/waybar/scripts/theme.py — не редактировать вручную.",
        "// Цвета таблетки раскладки (Waybar → theme.jsonc → colors.lang)",
        "import QtQuick",
        "",
        "QtObject {",
        f'    readonly property color engBg: "{qml_color(lang.get("eng_bg"), "#ffb0e0ae")}"',
        f'    readonly property color engFg: "{qml_color(lang.get("eng_fg"), "#ff14201b")}"',
        f'    readonly property color rusBg: "{qml_color(lang.get("rus_bg"), "#ffc5aee0")}"',
        f'    readonly property color rusFg: "{qml_color(lang.get("rus_fg"), "#ff14201b")}"',
        "}",
        "",
    ])


def update_lang_overlay_theme(colors: dict) -> bool:
    """Пишет Theme.qml для оверлея таблетки раскладки."""
    text = render_lang_overlay_theme(colors)
    QS_LANG_THEME.parent.mkdir(parents=True, exist_ok=True)
    if not QS_LANG_THEME.exists() or QS_LANG_THEME.read_text(encoding="utf-8") != text:
        QS_LANG_THEME.write_text(text, encoding="utf-8")
    return True


def render_lyrics_theme(colors: dict) -> str:
    """QML-файл с цветами компактной плашки субтитров.

    Плашка повторяет таблетку плеера Waybar: фон — основной акцент обоев,
    текст — контрастный к нему. Второй акцент — для индикатора live-распознавания.
    """
    mpris = colors.get("mpris", {}) or {}
    bg = qml_color(mpris.get("bg"), "#ffe0e0e0")
    fg = qml_color(mpris.get("fg"), "#ff141414")
    live = qml_color(mpris.get("expanded_bg"), "#ffb4befe")
    live_fg = qml_color(mpris.get("expanded_fg"), "#ff1b1b2b")

    def with_alpha(color: str, alpha: str) -> str:
        return f"#{alpha}{color[-6:]}"

    return "\n".join([
        "// Сгенерировано ~/.config/waybar/scripts/theme.py — не редактировать вручную.",
        "// Цвета плашки субтитров: та же таблетка плеера, что в Waybar",
        "// (Waybar → theme.jsonc → colors.mpris, акценты из текущих обоев).",
        "import QtQuick",
        "",
        "QtObject {",
        f'    readonly property color bg: "{bg}"',
        f'    readonly property color fg: "{fg}"',
        f'    readonly property color muted: "{with_alpha(fg, "66")}"',
        f'    readonly property color dim: "{with_alpha(fg, "40")}"',
        f'    readonly property color track: "{with_alpha(fg, "26")}"',
        f'    readonly property color live: "{live}"',
        f'    readonly property color liveFg: "{live_fg}"',
        "}",
        "",
    ])


def update_lyrics_theme(colors: dict) -> bool:
    """Пишет Theme.qml для плашки субтитров."""
    text = render_lyrics_theme(colors)
    QS_LYRICS_THEME.parent.mkdir(parents=True, exist_ok=True)
    if not QS_LYRICS_THEME.exists() or QS_LYRICS_THEME.read_text(encoding="utf-8") != text:
        QS_LYRICS_THEME.write_text(text, encoding="utf-8")
    return True


# --------------------------------------------------------------------------
# Fastfetch
# --------------------------------------------------------------------------
def normalize_hex(value: object, fallback: str) -> str:
    """Приводит цвет из theme.jsonc / foot к виду #rrggbb."""
    if not isinstance(value, str):
        return fallback
    value = value.strip()
    if re.fullmatch(r"[0-9a-fA-F]{6}", value):
        return f"#{value}"
    if re.fullmatch(r"[0-9a-fA-F]{3}", value):
        return f"#{value}"
    if parse_hex(value):
        return value
    return fallback


def fastfetch_logo(cfg: dict) -> tuple[str, str]:
    """Возвращает (тип, путь) логотипа. icon.png приоритетнее всего."""
    ff_cfg = cfg.get("fastfetch", {}) or {}
    logo_type = str(ff_cfg.get("logo_type", "chafa"))

    if FASTFETCH_ICON.is_file():
        return logo_type, str(FASTFETCH_ICON)

    fallback = ff_cfg.get("fallback_logo")
    if fallback:
        path = Path(os.path.expanduser(str(fallback)))
        if path.is_file():
            return logo_type, str(path)

    return "none", ""


def fastfetch_palette(cfg: dict, accents: tuple[str, str] | None,
                      foot_dark: dict[str, str] | None) -> dict[str, str]:
    """Роли цветов для шаблона fastfetch (без решётки не бывает — всё в #hex)."""
    ff_cfg = cfg.get("fastfetch", {}) or {}

    dark = dict((cfg.get("foot", {}) or {}).get("dark", {}) or {})
    if foot_dark:
        dark.update(foot_dark)

    if accents:
        primary, secondary = accents
    else:
        primary = normalize_hex(
            ff_cfg.get("primary", dark.get("regular6")), "#7be9ca"
        )
        secondary = normalize_hex(
            ff_cfg.get("secondary", dark.get("regular4")), "#b4befe"
        )

    foreground = normalize_hex(ff_cfg.get("foreground", dark.get("foreground")), "#e9ece9")
    muted = normalize_hex(ff_cfg.get("muted", dark.get("bright0")), "#657864")
    dim = normalize_hex(ff_cfg.get("dim", dark.get("regular0")), "#435143")

    return {
        "primary": primary,
        "secondary": secondary,
        "foreground": foreground,
        "muted": muted,
        "dim": dim,
    }


def render_fastfetch(cfg: dict, accents: tuple[str, str] | None,
                     foot_dark: dict[str, str] | None) -> str | None:
    """Подставляет цвета и логотип в config.template.jsonc."""
    ff_cfg = cfg.get("fastfetch", {}) or {}
    if not ff_cfg.get("enabled", True):
        return None
    if not FASTFETCH_TEMPLATE.is_file():
        return None

    palette = fastfetch_palette(cfg, accents, foot_dark)
    logo_type, logo_source = fastfetch_logo(cfg)
    palette["logo_type"] = logo_type
    palette["logo_source"] = logo_source

    template = FASTFETCH_TEMPLATE.read_text(encoding="utf-8")
    rendered = re.sub(r"@([a-z_]+)", lambda m: palette.get(m.group(1), m.group(0)), template)

    header = (
        "// Сгенерировано ~/.config/waybar/scripts/theme.py — не редактировать вручную.\n"
        f"// Шаблон: {FASTFETCH_TEMPLATE}\n"
        "// Правьте шаблон и запускайте theme.py --reload (или fasticon).\n"
    )
    # Комментарий ставим перед первой строкой, сохраняя $schema в начале объекта.
    return header + rendered.lstrip()


def update_fastfetch(cfg: dict, accents: tuple[str, str] | None,
                     foot_dark: dict[str, str] | None) -> bool:
    """Пишет config.jsonc, если он изменился."""
    text = render_fastfetch(cfg, accents, foot_dark)
    if text is None:
        return False

    FASTFETCH_CONFIG.parent.mkdir(parents=True, exist_ok=True)
    if not FASTFETCH_CONFIG.exists() or FASTFETCH_CONFIG.read_text(encoding="utf-8") != text:
        FASTFETCH_CONFIG.write_text(text, encoding="utf-8")
    return True


# --------------------------------------------------------------------------
# Сборка theme.css
# --------------------------------------------------------------------------
def apply_wallpaper_theme(colors: dict, primary: str, secondary: str) -> None:
    colors["workspaces"]["active_bg"] = primary
    colors["workspaces"]["active_fg"] = contrast_fg(primary)

    # Иконки в центре (переключатель звука) — акцент обоев, как у
    # уведомлений; на затемнённой плашке так они читаются на любом фоне.
    colors["center"]["fg"] = primary

    colors["sysinfo"]["cpu_bg"] = primary
    colors["sysinfo"]["cpu_fg"] = contrast_fg(primary)
    colors["sysinfo"]["cpu_border"] = to_rgba(primary, 0.6)
    colors["sysinfo"]["gpu_bg"] = secondary
    colors["sysinfo"]["gpu_fg"] = contrast_fg(secondary)
    colors["sysinfo"]["gpu_border"] = to_rgba(secondary, 0.6)

    colors["clock"]["am_bg"] = primary
    colors["clock"]["am_fg"] = contrast_fg(primary)
    colors["clock"]["pm_bg"] = secondary
    colors["clock"]["pm_fg"] = contrast_fg(secondary)

    colors["lang"]["eng_bg"] = primary
    colors["lang"]["eng_fg"] = contrast_fg(primary)
    colors["lang"]["rus_bg"] = secondary
    colors["lang"]["rus_fg"] = contrast_fg(secondary)

    colors["mpris"]["bg"] = primary
    colors["mpris"]["fg"] = contrast_fg(primary)
    colors["mpris"]["expanded_bg"] = secondary
    colors["mpris"]["expanded_fg"] = contrast_fg(secondary)

    colors["audio"]["bg"] = secondary
    colors["audio"]["fg"] = contrast_fg(secondary)

    colors["network"]["bg"] = primary
    colors["network"]["fg"] = contrast_fg(primary)

    colors["power"]["bg"] = secondary
    colors["power"]["fg"] = contrast_fg(secondary)


def render(cfg: dict, wallpaper: Path | None, wallpaper_enabled: bool,
           accents: tuple[str, str] | None, source_note: str | None = None) -> str:
    colors = json.loads(json.dumps(cfg.get("colors", {})))  # глубокая копия

    if wallpaper_enabled and accents:
        apply_wallpaper_theme(colors, *accents)

    if source_note is None:
        source_note = "статичная тема из theme.jsonc"

    lines = [
        "/* Сгенерировано ~/.config/waybar/scripts/theme.py — не редактировать вручную.",
        f"   Источник: {source_note}",
        "   Правьте ~/.config/waybar/theme.jsonc и запускайте theme.py --reload. */",
        "",
    ]

    for group, values in colors.items():
        for key, value in values.items():
            lines.append(f"@define-color {group}_{key} {value};")
        lines.append("")

    return "\n".join(lines).rstrip() + "\n"


def reload_waybar() -> None:
    subprocess.run(["pkill", "-SIGUSR2", "-x", "waybar"], capture_output=True)


def main() -> int:
    parser = argparse.ArgumentParser(description="Сгенерировать темы Waybar и foot")
    parser.add_argument("--wallpaper", help="путь к обоям (иначе берётся текущие)")
    parser.add_argument("--if-enabled", action="store_true", help="выйти, если режим обоев выключен")
    parser.add_argument("--reload", action="store_true", help="применить темы (Waybar + открытый foot)")
    parser.add_argument("--print", dest="print_only", action="store_true", help="только вывести CSS")
    parser.add_argument("--accent-mode", choices=("dual", "single", "toggle"), help="переключить режим акцентов (dual/single/toggle)")
    args = parser.parse_args()

    if args.accent_mode:
        cfg_text = CONFIG.read_text(encoding="utf-8")
        m = re.search(r'(?m)^([ \t]*)"accent_mode"[ \t]*:[ \t]*"(dual|single)"', cfg_text)
        cur = m.group(2) if m else "dual"
        target = ("dual" if cur == "single" else "single") if args.accent_mode == "toggle" else args.accent_mode
        if m:
            cfg_text = re.sub(
                r'(?m)^([ \t]*)"accent_mode"[ \t]*:[ \t]*"(dual|single)"',
                rf'\1"accent_mode": "{target}"',
                cfg_text,
                count=1,
            )
        else:
            cfg_text = re.sub(
                r'(?m)^([ \t]*)"enabled"[ \t]*:[ \t]*(true|false)([ \t]*,?)',
                lambda match: f'{match.group(1)}"enabled": {match.group(2)}{match.group(3) or ","}\n{match.group(1)}"accent_mode": "{target}"',
                cfg_text,
                count=1,
            )
        CONFIG.write_text(cfg_text, encoding="utf-8")
        print(f"режим акцентов: {target}", file=sys.stderr)

    try:
        cfg = load_config()
    except (OSError, json.JSONDecodeError) as exc:
        print(f"ошибка чтения {CONFIG}: {exc}", file=sys.stderr)
        return 1

    wallpaper_cfg = cfg.get("wallpaper", {}) or {}
    wallpaper_enabled = bool(wallpaper_cfg.get("enabled", False))

    if args.if_enabled and not wallpaper_enabled:
        return 0

    wallpaper = wallpaper_path(args.wallpaper) if wallpaper_enabled else None
    hist: list[tuple[int, tuple[float, float, float]]] = []
    accents: tuple[str, str] | None = None
    monochrome = False

    if wallpaper_enabled and wallpaper:
        img = image_for_palette(wallpaper)
        if img is not None:
            hist = histogram(img, int(wallpaper_cfg.get("palette_size", 16)))
            accents = pick_accents(hist, wallpaper_cfg)
            if accents is None and hist and wallpaper_cfg.get("monochrome_fallback", True):
                # Нейтральные акценты — только если в обоях действительно
                # нет насыщенных цветов (единичные цветные пиксели не в счёт).
                min_sat = float(wallpaper_cfg.get("min_source_saturation", 0.22))
                total = sum(count for count, _ in hist) or 1
                colored = sum(
                    count for count, rgb in hist
                    if rgb_to_hls(*rgb)[2] >= min_sat
                )
                if colored / total < 0.02:
                    accents = monochrome_accents(hist, wallpaper_cfg)
                    monochrome = accents is not None
        if accents:
            accent_mode = str(wallpaper_cfg.get("accent_mode", "dual")).strip().lower()
            if accent_mode in ("single", "one", "primary", "mono"):
                accents = (accents[0], accents[0])
            kind = "монохромные акценты" if monochrome else "палитра обоев"
            mode_suffix = " (только основной)" if accent_mode in ("single", "one", "primary", "mono") else ""
            print(f"{kind}{mode_suffix}: {accents[0]} / {accents[1]}", file=sys.stderr)
        else:
            print("не удалось извлечь цвета из обоев, оставляю статичную тему", file=sys.stderr)

    if monochrome:
        source_note = f"монохромные обои — нейтральные акценты: {wallpaper}"
    elif wallpaper_enabled and accents:
        source_note = f"цвета из обоев: {wallpaper}"
    elif wallpaper_enabled and wallpaper:
        source_note = f"в обоях нет акцентов — статичная тема из theme.jsonc: {wallpaper}"
    else:
        source_note = "обои недоступны — используется статичная тема из theme.jsonc"

    css = render(cfg, wallpaper, wallpaper_enabled, accents, source_note)

    # Цвета для QML-оверлея раскрытой таблетки нагрузки — те же, что в theme.css.
    overlay_colors = json.loads(json.dumps(cfg.get("colors", {})))
    if wallpaper_enabled and accents:
        apply_wallpaper_theme(overlay_colors, *accents)

    foot_dark = foot_wallpaper_dark(*accents, hist) if accents else None
    foot_ini = render_foot(cfg, foot_dark)
    kitty_theme = render_kitty(cfg, foot_dark)
    if wallpaper_enabled:
        nvim_source = source_note
    else:
        nvim_source = "статичная тема из theme.jsonc"
    nvim_colors = nvim_palette({**(cfg.get("foot", {}).get("dark", {}) or {}), **(foot_dark or {})})
    nvim_lua = render_nvim(nvim_colors, nvim_source)
    starship_override = starship_wallpaper_colors(*accents) if accents else None
    cava_colors = cava_wallpaper_gradient(*accents) if accents else None

    if args.print_only:
        sys.stdout.write(css)
        return 0

    try:
        OUTPUT.write_text(css, encoding="utf-8")
        FOOT_OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        FOOT_OUTPUT.write_text(foot_ini, encoding="utf-8")
        KITTY_THEME.parent.mkdir(parents=True, exist_ok=True)
        KITTY_THEME.write_text(kitty_theme, encoding="utf-8")
        # Neovim может не устанавливаться: не создаём ему конфиг-каталог.
        if (Path.home() / ".config/nvim").is_dir():
            NVIM_THEME.parent.mkdir(parents=True, exist_ok=True)
            NVIM_THEME.write_text(nvim_lua, encoding="utf-8")
        update_starship(cfg, starship_override)
        cava_written = update_cava(cfg, cava_colors)
        fastfetch_written = update_fastfetch(cfg, accents, foot_dark)
        dunst_primary, dunst_secondary = update_dunst(cfg, accents)
        update_qml_theme(cfg, accents)
        update_sysinfo_overlay_theme(overlay_colors)
        update_lang_overlay_theme(overlay_colors)
        update_lyrics_theme(overlay_colors)
    except OSError as exc:
        print(f"не удалось записать тему: {exc}", file=sys.stderr)
        return 1

    print(f"записано {OUTPUT}", file=sys.stderr)
    print(f"записано {FOOT_OUTPUT}", file=sys.stderr)
    print(f"записано {KITTY_THEME}", file=sys.stderr)
    print(f"записано {NVIM_THEME}", file=sys.stderr)
    print(f"обновлён {STARSHIP_CONFIG}", file=sys.stderr)
    if cava_written:
        print(f"обновлён {CAVA_CONFIG}", file=sys.stderr)
    if fastfetch_written:
        print(f"обновлён {FASTFETCH_CONFIG}", file=sys.stderr)
    print(
        f"обновлён {DUNST_DROPIN} (акценты {dunst_primary} / {dunst_secondary})",
        file=sys.stderr,
    )
    print(f"обновлён {QML_THEME}", file=sys.stderr)
    print(f"обновлён {QS_SYSINFO_THEME}", file=sys.stderr)
    print(f"обновлён {QS_LANG_THEME}", file=sys.stderr)
    print(f"обновлён {QS_LYRICS_THEME}", file=sys.stderr)
    if args.reload:
        reload_waybar()
        print("Waybar перезагружен", file=sys.stderr)
        if foot_dark:
            reload_foot({**cfg.get("foot", {}).get("dark", {}), **foot_dark})
        else:
            reload_foot(cfg.get("foot", {}).get("dark", {}))
        print("Цвета foot обновлены", file=sys.stderr)
        reload_kitty()
        print("Цвета kitty обновлены", file=sys.stderr)
        reload_cava()
        print("Цвета cava обновлены", file=sys.stderr)
        if reload_dunst():
            print("Dunst перезагружен", file=sys.stderr)
        else:
            print("dunst не запущен — тема уведомлений применится при старте", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

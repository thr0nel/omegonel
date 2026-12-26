#!/usr/bin/env bash
# ============================================================================
#  build-wvkbd-mobile.sh — собрать wvkbd с мобильной раскладкой как на макете
# ============================================================================
#  Итог:
#    * landscape-раскладка: верхний ряд CTRL ESC Tab стрелки Home «скрыть»,
#      цифры, QWERTY, Shift, нижний ряд ?123 , 🌐 English . ⏎;
#    * кнопка 🌐 переключает English <-> Русский;
#    * отдельные слои символов для обоих языков;
#    * кнопка Win (верхний правый угол) — модификатор Super.
#
#  Запуск:  omegonel wvkbd-build   (или ./profiles/phone/scripts/build-wvkbd-mobile.sh)
# ============================================================================
set -euo pipefail

WVKBD_VER="${WVKBD_VER:-0.21}"
URL="https://git.sr.ht/~proycon/wvkbd/archive/v${WVKBD_VER}.tar.gz"
BUILD_ROOT="${XDG_CACHE_HOME:-$HOME/.cache}/omegonel/wvkbd-${WVKBD_VER}"
SRC="$BUILD_ROOT/wvkbd-v${WVKBD_VER}"
INSTALL_DIR="${WVKBD_INSTALL_DIR:-$HOME/.local/bin}"
DEPS=(base-devel wayland wayland-protocols pango cairo libxkbcommon fontconfig scdoc pkgconf curl)

SUDO=""
if [[ $EUID -ne 0 ]]; then
    SUDO="sudo"
fi

install_deps() {
    local missing=()
    local p
    for p in "${DEPS[@]}"; do
        pacman -Q "$p" >/dev/null 2>&1 || missing+=("$p")
    done
    if (( ${#missing[@]} )); then
        echo "Устанавливаю зависимости: ${missing[*]}"
        $SUDO pacman -S --needed --noconfirm "${missing[@]}"
    fi
}

fetch() {
    mkdir -p "$BUILD_ROOT"
    if [[ ! -f "$BUILD_ROOT/v${WVKBD_VER}.tar.gz" ]]; then
        curl -fL -o "$BUILD_ROOT/v${WVKBD_VER}.tar.gz" "$URL"
    fi
    rm -rf "$SRC"
    tar -C "$BUILD_ROOT" -xzf "$BUILD_ROOT/v${WVKBD_VER}.tar.gz"
}

patch_sources() {
    python3 - "$SRC" <<'PY'
import pathlib
import sys

src = pathlib.Path(sys.argv[1])
layout_p = src / "layout.mobintl.h"
config_p = src / "config.mobintl.h"
keyboard_p = src / "keyboard.c"
keyboard_h_p = src / "keyboard.h"


def replace_block(text, marker, new_block):
    start = text.index(marker)
    end = text.index("\n};", start) + len("\n};")
    return text[:start] + new_block + text[end:]


def insert_after_block(text, marker, new_block):
    start = text.index(marker)
    end = text.index("\n};", start) + len("\n};")
    return text[:end] + "\n\n" + new_block + text[end:]


TOP_ROW = """  {"CTRL", "CTRL", 1.0, Mod, Ctrl, .scheme = 1},
  {"ESC", "ESC", 1.0, Code, KEY_ESC, .scheme = 1},
  {"⇥", "⇥", 1.0, Code, KEY_TAB, .shift_code = KEY_INSERT, .scheme = 1},
  {"↑", "↑", 1.0, Code, KEY_UP, .scheme = 1},
  {"↓", "↓", 1.0, Code, KEY_DOWN, .scheme = 1},
  {"←", "←", 1.0, Code, KEY_LEFT, .scheme = 1},
  {"→", "→", 1.0, Code, KEY_RIGHT, .scheme = 1},
  {"Home", "Home", 1.0, Code, KEY_HOME, .scheme = 1},
  {"Win", "Win", 1.0, Mod, Super, .scheme = 1},
  {"", "", 0.0, EndRow},
"""

DIGITS_ROW = """  {"1", "!", 1.0, Code, KEY_1},
  {"2", "@", 1.0, Code, KEY_2},
  {"3", "#", 1.0, Code, KEY_3},
  {"4", "$", 1.0, Code, KEY_4},
  {"5", "%", 1.0, Code, KEY_5},
  {"6", "^", 1.0, Code, KEY_6},
  {"7", "&", 1.0, Code, KEY_7},
  {"8", "*", 1.0, Code, KEY_8},
  {"9", "(", 1.0, Code, KEY_9},
  {"0", ")", 1.0, Code, KEY_0},
  {"", "", 0.0, EndRow},
"""


def cstr(s):
    return s.replace("\\", "\\\\").replace('"', '\\"')


def bottom_row(special_layout, space_label, globe_target, scheme_abc=1):
    return f"""  {{"?123", "?123", 1.5, Layout, 0, &layouts[{special_layout}], .scheme = 3}},
  {{",", ",", 0.75, Copy, 0x2c, 0, 0x2c}},
  {{"🌐", "🌐", 1.0, Layout, 0, &layouts[{globe_target}], .scheme = 1}},
  {{"{space_label}", "{space_label}", 4.25, Code, KEY_SPACE}},
  {{".", ".", 0.75, Copy, 0x2e, 0, 0x2e}},
  {{"⏎", "⏎", 1.75, Code, KEY_ENTER, .scheme = 2}},
"""

KEYS_LANDSCAPE = """static struct key keys_landscape[] = {
""" + TOP_ROW + """
""" + DIGITS_ROW + """
  {"q", "Q", 1.0, Code, KEY_Q},
  {"w", "W", 1.0, Code, KEY_W},
  {"e", "E", 1.0, Code, KEY_E},
  {"r", "R", 1.0, Code, KEY_R},
  {"t", "T", 1.0, Code, KEY_T},
  {"y", "Y", 1.0, Code, KEY_Y},
  {"u", "U", 1.0, Code, KEY_U},
  {"i", "I", 1.0, Code, KEY_I},
  {"o", "O", 1.0, Code, KEY_O},
  {"p", "P", 1.0, Code, KEY_P},
  {"", "", 0.0, EndRow},

  {"", "", 0.5, Pad, .scheme = 1},
  {"a", "A", 1.0, Code, KEY_A},
  {"s", "S", 1.0, Code, KEY_S},
  {"d", "D", 1.0, Code, KEY_D},
  {"f", "F", 1.0, Code, KEY_F},
  {"g", "G", 1.0, Code, KEY_G},
  {"h", "H", 1.0, Code, KEY_H},
  {"j", "J", 1.0, Code, KEY_J},
  {"k", "K", 1.0, Code, KEY_K},
  {"l", "L", 1.0, Code, KEY_L},
  {"", "", 0.5, Pad, .scheme = 1},
  {"", "", 0.0, EndRow},

  {"⇧", "⇫", 1.5, Mod, Shift, .scheme = 1},
  {"z", "Z", 1.0, Code, KEY_Z},
  {"x", "X", 1.0, Code, KEY_X},
  {"c", "C", 1.0, Code, KEY_C},
  {"v", "V", 1.0, Code, KEY_V},
  {"b", "B", 1.0, Code, KEY_B},
  {"n", "N", 1.0, Code, KEY_N},
  {"m", "M", 1.0, Code, KEY_M},
  {"⌫", "⌫", 1.5, Code, KEY_BACKSPACE, .scheme = 1},
  {"", "", 0.0, EndRow},

""" + bottom_row("LandscapeSpecial", "English", "CyrillicLandscape") + """  /* end of layout */
  {"", "", 0.0, Last},
};"""

KEYS_CYRILLIC_LANDSCAPE = """static struct key keys_cyrillic_landscape[] = {
""" + TOP_ROW + """
  {"1", "!", 1.0, Code, KEY_1},
  {"2", "@", 1.0, Code, KEY_2},
  {"3", "#", 1.0, Code, KEY_3},
  {"4", "$", 1.0, Code, KEY_4},
  {"5", "%", 1.0, Code, KEY_5},
  {"6", "^", 1.0, Code, KEY_6},
  {"7", "&", 1.0, Code, KEY_7},
  {"8", "*", 1.0, Code, KEY_8},
  {"9", "(", 1.0, Code, KEY_9},
  {"0", ")", 1.0, Code, KEY_0},
  {"ё", "Ё", 1.0, Code, KEY_GRAVE},
  {"", "", 0.0, EndRow},

  {"й", "Й", 1.0, Code, KEY_Q},
  {"ц", "Ц", 1.0, Code, KEY_W},
  {"у", "У", 1.0, Code, KEY_E},
  {"к", "К", 1.0, Code, KEY_R},
  {"е", "Е", 1.0, Code, KEY_T},
  {"н", "Н", 1.0, Code, KEY_Y},
  {"г", "Г", 1.0, Code, KEY_U},
  {"ш", "Ш", 1.0, Code, KEY_I},
  {"щ", "Щ", 1.0, Code, KEY_O},
  {"з", "З", 1.0, Code, KEY_P},
  {"х", "Х", 1.0, Code, KEY_LEFTBRACE},
  {"ъ", "Ъ", 1.0, Code, KEY_RIGHTBRACE},
  {"", "", 0.0, EndRow},

  {"", "", 0.5, Pad, .scheme = 1},
  {"ф", "Ф", 1.0, Code, KEY_A},
  {"ы", "Ы", 1.0, Code, KEY_S},
  {"в", "В", 1.0, Code, KEY_D},
  {"а", "А", 1.0, Code, KEY_F},
  {"п", "П", 1.0, Code, KEY_G},
  {"р", "Р", 1.0, Code, KEY_H},
  {"о", "О", 1.0, Code, KEY_J},
  {"л", "Л", 1.0, Code, KEY_K},
  {"д", "Д", 1.0, Code, KEY_L},
  {"ж", "Ж", 1.0, Code, KEY_SEMICOLON},
  {"э", "Э", 1.0, Code, KEY_APOSTROPHE},
  {"", "", 0.5, Pad, .scheme = 1},
  {"", "", 0.0, EndRow},

  {"⇧", "⇫", 1.5, Mod, Shift, .scheme = 1},
  {"я", "Я", 1.0, Code, KEY_Z},
  {"ч", "Ч", 1.0, Code, KEY_X},
  {"с", "С", 1.0, Code, KEY_C},
  {"м", "М", 1.0, Code, KEY_V},
  {"и", "И", 1.0, Code, KEY_B},
  {"т", "Т", 1.0, Code, KEY_N},
  {"ь", "Ь", 1.0, Code, KEY_M},
  {"б", "Б", 1.0, Code, KEY_COMMA},
  {"ю", "Ю", 1.0, Code, KEY_DOT},
  {"⌫", "⌫", 1.5, Code, KEY_BACKSPACE, .scheme = 1},
  {"", "", 0.0, EndRow},

""" + bottom_row("CyrillicSpecial", "Русский", "Landscape") + """  /* end of layout */
  {"", "", 0.0, Last},
};"""


def symbol_row(symbols):
    out = []
    for ch in symbols:
        cp = ord(ch)
        label = cstr(ch)
        out.append(f'  {{"{label}", "{label}", 1.0, Copy, {hex(cp)}, 0, {hex(cp)}}},')
    return "\n".join(out) + '\n  {"", "", 0.0, EndRow},\n'


SPECIAL_TOP = TOP_ROW
SPECIAL_BOTTOM = """  {{"ABC", "ABC", 1.5, Layout, 0, &layouts[{lang}], .scheme = 1}},
  {{",", ",", 0.75, Copy, 0x2c, 0, 0x2c}},
  {{"🌐", "🌐", 1.0, Layout, 0, &layouts[{globe}], .scheme = 1}},
  {{"{space}", "{space}", 4.25, Code, KEY_SPACE}},
  {{".", ".", 0.75, Copy, 0x2e, 0, 0x2e}},
  {{"⏎", "⏎", 1.75, Code, KEY_ENTER, .scheme = 2}},
  {{"", "", 0.0, Last}},
}};"""

KEYS_LANDSCAPE_SPECIAL = """static struct key keys_landscape_special[] = {
""" + SPECIAL_TOP + "\n" + DIGITS_ROW + "\n" + symbol_row("@#$%&*()-+") + "\n" + symbol_row("[]{}|;:'\"/\\") + "\n" + SPECIAL_BOTTOM.format(lang="Landscape", globe="CyrillicLandscape", space="English")

KEYS_CYRILLIC_SPECIAL = """static struct key keys_cyrillic_special[] = {
""" + SPECIAL_TOP + "\n" + DIGITS_ROW + "\n" + symbol_row("@#$%&*()-+") + "\n" + symbol_row("[]{}|;:'\"/\\") + "\n" + SPECIAL_BOTTOM.format(lang="CyrillicLandscape", globe="Landscape", space="Русский")

layout = layout_p.read_text()

# --- новые enum-идентификаторы -------------------------------------------------
if "\tCyrillicLandscape," not in layout:
    layout = layout.replace("\tCyrillic,\n\tArabic,", "\tCyrillic,\n\tCyrillicLandscape,\n\tCyrillicSpecial,\n\tArabic,", 1)

# --- объявления массивов ключей ------------------------------------------------
if "keys_cyrillic_landscape[]" not in layout:
    layout = layout.replace(
        "  keys_cyrillic[], keys_arabic[],",
        "  keys_cyrillic[], keys_cyrillic_landscape[], keys_cyrillic_special[], keys_arabic[],",
        1,
    )

# --- записи в таблице layouts[] ------------------------------------------------
if "[CyrillicLandscape]" not in layout:
    layout = layout.replace(
        '  [Cyrillic] = {keys_cyrillic, "cyrillic", "cyrillic", true},',
        '  [Cyrillic] = {keys_cyrillic, "cyrillic", "cyrillic", true},\n'
        '  [CyrillicLandscape] = {keys_cyrillic_landscape, "cyrillic", "cyrilliclandscape", true},\n'
        '  [CyrillicSpecial] = {keys_cyrillic_special, "cyrillic", "cyrillicspecial", false},',
        1,
    )

# --- сами раскладки ------------------------------------------------------------
layout = replace_block(layout, "static struct key keys_landscape[] = {", KEYS_LANDSCAPE)
layout = replace_block(layout, "static struct key keys_landscape_special[] = {", KEYS_LANDSCAPE_SPECIAL)
layout = insert_after_block(layout, "static struct key keys_cyrillic[] = {", KEYS_CYRILLIC_LANDSCAPE)
layout = insert_after_block(layout, "static struct key keys_cyrillic_landscape[] = {", KEYS_CYRILLIC_SPECIAL)

# Глобус: монохромный глиф Nerd Font вместо цветного эмодзи
layout = layout.replace("🌐", "\\uf0ac")

# upstream-опечатки в кириллице
layout = layout.replace('{"c", "С", 1.0, Code, KEY_C}', '{"с", "С", 1.0, Code, KEY_C}')
layout = layout.replace('{"ш", "ш", 1.0, Code, KEY_I}', '{"ш", "Ш", 1.0, Code, KEY_I}')
layout = layout.replace('{"щ", "щ", 1.0, Code, KEY_O}', '{"щ", "Щ", 1.0, Code, KEY_O}')
layout_p.write_text(layout)

# --- config: цвета, скругления, порядок слоёв ----------------------------------
config_p.write_text("""#ifndef config_h_INCLUDED
#define config_h_INCLUDED

#define DEFAULT_FONT "Sans 14"
#define DEFAULT_ROUNDING 10
#define SHIFT_SPACE_IS_TAB
static const int transparency = 255;

static struct clr_scheme schemes[] = {
{
  /* 0: обычные клавиши */
  .bg = {.bgra = {20, 20, 20, transparency}},
  .fg = {.bgra = {75, 75, 75, transparency}},
  .high = {.bgra = {110, 110, 110, transparency}},
  .swipe = {.bgra = {100, 255, 100, 64}},
  .text = {.color = UINT32_MAX},
  .text_press = {.color = UINT32_MAX},
  .text_swipe = {.color = UINT32_MAX},
  .font = DEFAULT_FONT,
  .rounding = DEFAULT_ROUNDING,
},
{
  /* 1: модификаторы */
  .bg = {.bgra = {20, 20, 20, transparency}},
  .fg = {.bgra = {42, 42, 42, transparency}},
  .high = {.bgra = {74, 74, 74, transparency}},
  .swipe = {.bgra = {100, 255, 100, 64}},
  .text = {.color = UINT32_MAX},
  .text_press = {.color = UINT32_MAX},
  .text_swipe = {.color = UINT32_MAX},
  .font = DEFAULT_FONT,
  .rounding = DEFAULT_ROUNDING,
},
{
  /* 2: Enter */
  .bg = {.bgra = {20, 20, 20, transparency}},
  .fg = {.bgra = {95, 74, 27, transparency}},
  .high = {.bgra = {136, 107, 42, transparency}},
  .swipe = {.bgra = {100, 255, 100, 64}},
  .text = {.color = UINT32_MAX},
  .text_press = {.color = UINT32_MAX},
  .text_swipe = {.color = UINT32_MAX},
  .font = DEFAULT_FONT,
  .rounding = DEFAULT_ROUNDING,
},
{
  /* 3: ?123 */
  .bg = {.bgra = {20, 20, 20, transparency}},
  .fg = {.bgra = {31, 31, 31, transparency}},
  .high = {.bgra = {62, 62, 62, transparency}},
  .swipe = {.bgra = {100, 255, 100, 64}},
  .text = {.color = UINT32_MAX},
  .text_press = {.color = UINT32_MAX},
  .text_swipe = {.color = UINT32_MAX},
  .font = DEFAULT_FONT,
  .rounding = DEFAULT_ROUNDING,
}
};

static enum layout_id layers[] = {
  Full,
  Cyrillic,
  Special,
  NumLayouts
};

static enum layout_id landscape_layers[] = {
  Landscape,
  LandscapeSpecial,
  CyrillicLandscape,
  CyrillicSpecial,
  NumLayouts
};

#endif // config_h_INCLUDED
""")

# --- keyboard.h: тип клавиши Hide ---------------------------------------------
kh = keyboard_h_p.read_text()
if "\tHide," not in kh:
    kh = kh.replace(
        "\tLast,      // Indicated the end of a layout",
        "\tHide,      // Close/hide the on-screen keyboard\n"
        "\tLast,      // Indicated the end of a layout",
        1,
    )
keyboard_h_p.write_text(kh)

# --- keyboard.c: обработка Hide + корректный layer_index ----------------------
kc = keyboard_p.read_text()
if "case Hide:" not in kc:
    needle = "    case NextLayer: //(also handles previous layer when shift modifier is on, or"
    kc = kc.replace(
        needle,
        "    case Hide:\n"
        "        exit(0);\n"
        "        break;\n"
        + needle,
        1,
    )

old = """kbd_get_layer_index(struct kbd *kb, struct layout *l)
{
    for (size_t i = 0; i < NumLayouts - 1; i++) {
        if (l == &kb->layouts[i]) {
            return i;
        }
    }
    return 0;
}"""
new = """kbd_get_layer_index(struct kbd *kb, struct layout *l)
{
    enum layout_id *sequence = kb->landscape ? kb->landscape_layers : kb->layers;
    for (size_t i = 0; sequence[i] != NumLayouts; i++) {
        if (l == &kb->layouts[sequence[i]]) {
            return i;
        }
    }
    return 0;
}"""
if new not in kc:
    if old not in kc:
        raise SystemExit("keyboard.c: kbd_get_layer_index: шаблон не найден")
    kc = kc.replace(old, new, 1)
keyboard_p.write_text(kc)

print("layout: новая landscape-раскладка + русская + символы")
print("config: 4 цветовые схемы, скругление 10, порядок слоёв")
print("keyboard: клавиша Hide и корректное переключение слоёв")
PY
}

build_install() {
    ( cd "$SRC" && make )
    install -Dm755 "$SRC/wvkbd-mobintl" "$INSTALL_DIR/wvkbd-mobintl"
}

restart_osk() {
    pkill -x wvkbd-mobintl 2>/dev/null || true
    sleep 0.5
    local bin="$INSTALL_DIR/wvkbd-mobintl"
    [[ -x "$bin" ]] || bin="wvkbd-mobintl"
    local height="${WVKBD_HEIGHT:-300}"
    local lheight="${WVKBD_LANDSCAPE_HEIGHT:-340}"
    if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
        nohup "$bin" -H "$height" -L "$lheight" --no-popup >/dev/null 2>&1 &
    fi
}

install_deps
fetch
patch_sources
build_install
restart_osk

echo "wvkbd ${WVKBD_VER} установлен: $INSTALL_DIR/wvkbd-mobintl"
echo "Landscape: English + Русский, переключение кнопкой 🌐."
echo "Откройте клавиатуру: Volume Up"

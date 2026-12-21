#!/usr/bin/env bash
# ============================================================================
#  build-wvkbd-mobile.sh — собрать wvkbd с клавишей Win (Super)
# ============================================================================
#  wvkbd из AUR/upstream не имеет Super в основном landscape-слое (только в
#  special). Скрипт скачивает пинованную версию, добавляет "Win" в
#  keys_full/keys_landscape, собирает и ставит /usr/bin/wvkbd-mobintl.
#
#  Запуск:  omegonel wvkbd-build   (или ./profiles/phone/scripts/build-wvkbd-mobile.sh)
# ============================================================================
set -euo pipefail

WVKBD_VER="${WVKBD_VER:-0.21}"
URL="https://git.sr.ht/~proycon/wvkbd/archive/v${WVKBD_VER}.tar.gz"
BUILD_ROOT="${XDG_CACHE_HOME:-$HOME/.cache}/omegonel/wvkbd-${WVKBD_VER}"
SRC="$BUILD_ROOT/wvkbd-v${WVKBD_VER}"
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

patch_layout() {
    python3 - "$SRC/layout.mobintl.h" <<'PY'
import pathlib
import sys

p = pathlib.Path(sys.argv[1])
s = p.read_text()
needle = '{"Ctr", "Ctr", 1.0, Mod, Ctrl, .scheme = 1},'
insert = '\n  {"Win", "Win", 1.0, Mod, Super, .scheme = 1},'


def patch_block(text, start):
    i = text.index(start)
    j = text.index("};", i)
    block = text[i:j]
    if '"Win"' in block:
        return text
    k = block.index(needle) + len(needle)
    return text[:i] + block[:k] + insert + block[k:] + text[j:]


for start in ("static struct key keys_full[] = {",
              "static struct key keys_landscape[] = {"):
    s = patch_block(s, start)

p.write_text(s)
print("layout: Win key added to keys_full and keys_landscape")
PY
}

build_install() {
    ( cd "$SRC" && make )
    $SUDO install -Dm755 "$SRC/wvkbd-mobintl" /usr/bin/wvkbd-mobintl
}

restart_osk() {
    pkill -x wvkbd-mobintl 2>/dev/null || true
    sleep 0.5
    if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
        nohup wvkbd-mobintl -L 220 \
            --press 6e6e6e --press-sp ffd60a \
            --text-press ffffff --text-press-sp 000000 \
            --no-popup >/dev/null 2>&1 &
    fi
}

install_deps
fetch
patch_layout
build_install
restart_osk

echo "wvkbd ${WVKBD_VER} установлен с клавишей Win (Super)"
echo "Откройте клавиатуру: Volume Up"

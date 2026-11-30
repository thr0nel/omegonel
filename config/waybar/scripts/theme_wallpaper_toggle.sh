#!/usr/bin/env bash
# Переключает режим "цвета под обои" в ~/.config/waybar/theme.jsonc.
# Меняет оформление Waybar, foot, starship, cava, fastfetch и dunst,
# затем сразу применяет его.
#
#   theme_wallpaper_toggle.sh          переключить
#   theme_wallpaper_toggle.sh on       включить
#   theme_wallpaper_toggle.sh off      выключить
#   theme_wallpaper_toggle.sh status   показать состояние

set -euo pipefail

CONFIG="$HOME/.config/waybar/theme.jsonc"
THEME="$HOME/.config/waybar/scripts/theme.py"

[[ -f "$CONFIG" ]] || { echo "нет файла $CONFIG" >&2; exit 1; }

current="$(sed -nE 's/^[[:space:]]*"enabled"[[:space:]]*:[[:space:]]*(true|false).*/\1/p' "$CONFIG" | head -n1)"
current="${current:-false}"

case "${1:-toggle}" in
    on|true|1) next=true ;;
    off|false|0) next=false ;;
    toggle) [[ "$current" == true ]] && next=false || next=true ;;
    status)
        echo "wallpaper colors: $current"
        exit 0
        ;;
    *)
        echo "usage: $0 [on|off|toggle|status]" >&2
        exit 2
        ;;
esac

if [[ "$next" != "$current" ]]; then
    sed -i -E "0,/^([[:space:]]*)\"enabled\"[[:space:]]*:[[:space:]]*(true|false)/s//\1\"enabled\": $next/" "$CONFIG"
fi

"$THEME" --reload
echo "wallpaper colors: $next"

#!/usr/bin/env bash
# ~/.config/waybar/scripts/sysinfo_overlay.sh
#
# Данные для оверлея ~/.config/quickshell/desktop/sysinfooverlay/SysinfoOverlay.qml.
# Оверлей показывает раскрытую (полную) левую таблетку Waybar поверх
# полноэкранных приложений — в остальное время её рисует сам Waybar.
#
# Вывод — одна строка JSON, поле visible=false означает «не показывать».
# Скрипт лёгкий: пока таблетка свёрнута, тяжёлый sysinfo.sh не вызывается.

set -u

STATE_DIR="${XDG_RUNTIME_DIR:-/tmp}/waybar-sysinfo"
# read — без запуска cat на каждом опросе (а он идёт раз в секунду).
mode=""
read -r mode 2>/dev/null < "$STATE_DIR/mode" || true
[ "$mode" = "full" ] || mode="compact"

if [ "$mode" != "full" ]; then
    printf '{"visible":false}\n'
    exit 0
fi

# Фуллскрин проверяем по клиентам, а не по activeworkspace.hasfullscreen:
# тот считает фуллскрином и «максимизированный» режим (fullscreen = 1),
# при котором Waybar остаётся на экране и оверлей был бы дублем.
active_ws="$(hyprctl -j activeworkspace 2>/dev/null | jq -r '.id // empty')"
covering="false"
if [ -n "$active_ws" ]; then
    covering="$(hyprctl -j clients 2>/dev/null | jq -r --argjson ws "$active_ws" \
        '[.[] | select(.workspace.id == $ws and .fullscreen >= 2)] | length > 0')"
fi
if [ "$covering" != "true" ]; then
    printf '{"visible":false}\n'
    exit 0
fi

fields="$(bash "$(dirname "$0")/sysinfo.sh" --fields)" || {
    printf '{"visible":false}\n'
    exit 0
}

# Добавляем visible=true без запуска jq: fields — однострочный JSON-объект.
printf '%s,"visible":true}\n' "${fields%\}}"

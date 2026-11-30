#!/usr/bin/env bash
# ~/.config/waybar/scripts/sysinfo_toggle.sh
#
# Переключает индикатор нагрузки Waybar между компактной таблеткой
# и полным режимом. Вызывается по ЛКМ на таблетку и по Super+Home.

set -u

STATE_DIR="${XDG_RUNTIME_DIR:-/tmp}/waybar-sysinfo"
STATE_FILE="$STATE_DIR/mode"
mkdir -p "$STATE_DIR"

mode="$(cat "$STATE_FILE" 2>/dev/null || printf 'compact')"
if [ "$mode" = "full" ]; then
    printf 'compact\n' > "$STATE_FILE"
else
    printf 'full\n' > "$STATE_FILE"
fi

# signal 8 в конфиге модуля custom/sysinfo: обновляем бар сразу,
# не дожидаясь очередного interval.
pkill -RTMIN+8 -x waybar 2>/dev/null || true

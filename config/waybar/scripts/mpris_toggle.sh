#!/usr/bin/env bash
# ~/.config/waybar/scripts/mpris_toggle.sh
#
# Переключает таблетку плеера между компактным режимом (только автор)
# и полным (название + автор). Вызывается по ЛКМ на таблетку.

set -u

STATE_DIR="${XDG_RUNTIME_DIR:-/tmp}/waybar-mpris"
STATE_FILE="$STATE_DIR/mode"
mkdir -p "$STATE_DIR"

mode="$(cat "$STATE_FILE" 2>/dev/null || printf 'compact')"
if [ "$mode" = "full" ]; then
    printf 'compact\n' > "$STATE_FILE"
else
    printf 'full\n' > "$STATE_FILE"
fi

# Скрипт плеера сам читает файл режима, поэтому сигнал бару не нужен.

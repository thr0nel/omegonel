#!/usr/bin/env bash
# ~/.config/waybar/scripts/audio_action.sh
#
# Переключает устройство вывода звука из Quickshell-центра управления.
# Аргумент 1 — имя sink'а из audio_devices.py.
# После смены переносит уже играющие потоки и обновляет Waybar.
set -u

sink="${1:-}"
[ -n "$sink" ] || exit 1

if ! pactl set-default-sink "$sink" >/dev/null 2>&1; then
    command -v notify-send >/dev/null 2>&1 \
        && notify-send -a "Звук" "Не удалось переключить вывод" "$sink"
    exit 1
fi

for input in $(pactl list short sink-inputs 2>/dev/null | awk '{print $1}'); do
    pactl move-sink-input "$input" "$sink" >/dev/null 2>&1 || true
done

pkill -RTMIN+5 -x waybar 2>/dev/null || true

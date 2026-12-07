#!/usr/bin/env bash
# Часы для waybar: текст + класс am/pm для цвета пилюли.
#
# 0:00–11:59  -> class "am" (мятный фон, как у индикатора CPU)
# 12:00–23:59 -> class "pm" (лавандовый фон, как у индикатора GPU)
#
# Печатает JSON, который waybar читает с return-type: "json".
# Версия на bash: printf с %(...)T — встроенный, Python больше не
# запускается каждую секунду. Поведение и формат те же, что у clock_pill.py.

set -u

printf -v clock_text '%(%H:%M:%S)T' -1
printf -v hour '%(%H)T' -1

if [ $((10#$hour)) -lt 12 ]; then
    cls="am"
else
    cls="pm"
fi

# U+F017 — иконка часов (Nerd Font), перед временем
printf '{"text":"\uf017 %s","class":"%s"}\n' "$clock_text" "$cls"

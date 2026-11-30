#!/usr/bin/env python3
"""Часы для waybar: текст + класс am/pm для цвета пилюли.

0:00–11:59  -> class "am" (мятный фон, как у индикатора CPU)
12:00–23:59 -> class "pm" (лавандовый фон, как у индикатора GPU)

Печатает JSON, который waybar читает с return-type: "json".
"""
import datetime
import json

now = datetime.datetime.now()
cls = "am" if now.hour < 12 else "pm"

print(json.dumps({
    # U+F017 — иконка часов (Nerd Font), перед временем
    "text": "\uf017 " + now.strftime("%H:%M:%S"),
    "class": cls,
}, ensure_ascii=False))

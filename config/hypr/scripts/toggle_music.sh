#!/usr/bin/env bash
if ! hyprctl clients | grep -A 10 "workspace:.*special:music" | grep -qi "class:.*firefox"; then
  hyprctl dispatch 'hl.dsp.exec_cmd("firefox --new-window https://music.yandex.ru/", { workspace = "special:music silent" })'
fi
hyprctl dispatch 'hl.dsp.workspace.toggle_special("music")'

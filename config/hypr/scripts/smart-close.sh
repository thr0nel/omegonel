#!/usr/bin/env bash
set -u

GRACE="${SMART_CLOSE_GRACE:-2}"
TERM_WAIT="${SMART_CLOSE_TERM_WAIT:-2}"

info=$(hyprctl activewindow -j 2>/dev/null)
addr=$(jq -r '.address // empty' <<<"$info")
[[ -z $addr || $addr == null ]] && exit 0

pid=$(jq -r '.pid // 0' <<<"$info")
class=$(jq -r '.class // "окно"' <<<"$info")
window_exists() {
  hyprctl clients -j 2>/dev/null | jq -e --arg a "$addr" 'any(.[]; .address == $a)' >/dev/null 2>&1
}

wait_gone() {
  for ((i = 0; i < $1; i++)); do
    window_exists || return 0
    sleep 0.1
  done
  ! window_exists
}

# 1. Штатное закрытие активного окна
hyprctl dispatch "hl.dsp.window.close()" >/dev/null 2>&1
wait_gone $((GRACE * 10)) && exit 0

# 2. Если окно не закрылось — приложение зависло
[[ $pid -le 1 || $pid -eq $$ ]] && exit 0
[[ $pid -eq $(pidof Hyprland 2>/dev/null || echo -1) ]] && exit 0

notify-send -u critical -a "Hyprland" "Приложение зависло" "$class не отвечает — закрываю принудительно" 2>/dev/null

kill -TERM "$pid" 2>/dev/null
pkill -TERM -P "$pid" 2>/dev/null
wait_gone $((TERM_WAIT * 10)) && exit 0

kill -KILL "$pid" 2>/dev/null
pkill -KILL -P "$pid" 2>/dev/null

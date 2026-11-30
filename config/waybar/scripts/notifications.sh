#!/usr/bin/env bash
# Индикатор уведомлений в Waybar + переключение левой панели Quickshell.

set -u

count="$(qs ipc -c desktop call notifications count 2>/dev/null || true)"
[[ "$count" =~ ^[0-9]+$ ]] || count=0

paused="$(qs ipc -c desktop call notifications paused 2>/dev/null || true)"

if [[ "$paused" == "true" ]]; then
    printf '{"text":"󰂛","class":"paused","tooltip":"Уведомления приостановлены"}\n'
elif (( count > 0 )); then
    printf '{"text":"󰂚 %s","class":"has","tooltip":"Уведомления: %s"}\n' "$count" "$count"
else
    printf '{"text":"󰂚","class":"empty","tooltip":"Уведомления"}\n'
fi

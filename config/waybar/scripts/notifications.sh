#!/usr/bin/env bash
# Индикатор уведомлений в Waybar + переключение левой панели Quickshell.
#
# Основной путь — прочитать файл состояния, который Quickshell обновляет
# при каждом изменении и сразу шлёт бару SIGRTMIN+9. Запуск `qs ipc`
# (≈45 мс CPU на вызов) остаётся только запасным вариантом.

set -u

STATE_FILE="${XDG_CACHE_HOME:-$HOME/.cache}/waybar/notifications.state"

count=""
paused_flag=""
if [ -r "$STATE_FILE" ]; then
    { read -r count; read -r paused_flag; } < "$STATE_FILE" 2>/dev/null || true
fi

if ! [[ "$count" =~ ^[0-9]+$ && "$paused_flag" =~ ^[01]$ ]]; then
    # Запасной путь: Quickshell ещё не перезагрузил конфиг или файла нет.
    status_line="$(qs ipc -c desktop call notifications status 2>/dev/null || true)"
    if [[ "$status_line" =~ ^([0-9]+)[[:space:]]+([01])$ ]]; then
        count="${BASH_REMATCH[1]}"
        paused_flag="${BASH_REMATCH[2]}"
    else
        count="$(qs ipc -c desktop call notifications count 2>/dev/null || true)"
        [[ "$count" =~ ^[0-9]+$ ]] || count=0
        paused_write="$(qs ipc -c desktop call notifications paused 2>/dev/null || true)"
        paused_flag=0
        [ "$paused_write" = "true" ] && paused_flag=1
    fi
fi

if [ "$paused_flag" = "1" ]; then
    printf '{"text":"󰂛","class":"paused","tooltip":"Уведомления приостановлены"}\n'
elif (( count > 0 )); then
    printf '{"text":"󰂚 %s","class":"has","tooltip":"Уведомления: %s"}\n' "$count" "$count"
else
    printf '{"text":"󰂚","class":"empty","tooltip":"Уведомления"}\n'
fi

#!/usr/bin/env bash
# ~/.config/waybar/scripts/network_action.sh
#
# Выполняет действие из Quickshell-центра управления (controlcenter).
# Аргумент 1 — строка action из network_items.py, аргумент 2 — пароль
# (только для connectpw:). После действия просит Waybar обновить пилюлю.
set -u

action="${1:-}"

notify() {
    command -v notify-send >/dev/null 2>&1 && notify-send -a "Сеть" "$1" "${2:-}"
}

refresh_bar() {
    pkill -RTMIN+7 -x waybar 2>/dev/null || true
}

case "$action" in
    disconnect:*)
        dev="${action#disconnect:}"
        if nmcli device disconnect "$dev" >/dev/null 2>&1; then
            notify "Отключено" "$dev"
        else
            notify "Не удалось отключить" "$dev"
        fi
        ;;
    radio:on)
        nmcli radio wifi on >/dev/null 2>&1 \
            && notify "Wi-Fi включён" \
            || notify "Не удалось включить Wi-Fi"
        ;;
    radio:off)
        nmcli radio wifi off >/dev/null 2>&1 \
            && notify "Wi-Fi выключен" \
            || notify "Не удалось выключить Wi-Fi"
        ;;
    connect:*)
        ssid="${action#connect:}"
        if nmcli --wait 20 device wifi connect "$ssid" </dev/null >/dev/null 2>&1; then
            notify "Подключено" "$ssid"
        else
            notify "Не удалось подключиться" "$ssid"
        fi
        ;;
    connectpw:*)
        ssid="${action#connectpw:}"
        if nmcli --wait 30 device wifi connect "$ssid" password "${2:-}" \
            </dev/null >/dev/null 2>&1; then
            notify "Подключено" "$ssid"
        else
            notify "Не удалось подключиться" "$ssid"
        fi
        ;;
    hidden)
        nm-connection-editor >/dev/null 2>&1 &
        ;;
    settings)
        nm-connection-editor >/dev/null 2>&1 &
        ;;
esac

refresh_bar

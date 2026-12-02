#!/usr/bin/env bash
# ~/.config/waybar/scripts/network_menu.sh
#
# Резервное rofi-меню управления сетью (основной интерфейс — controlcenter).
# Строит список на основе nmcli и показывает его через rofi dmenu:
#   - отключение активного проводного/Wi-Fi подключения;
#   - включение/выключение Wi-Fi и подключение к видимым сетям;
#   - скрытая сеть;
#   - запуск nm-connection-editor для тонкой настройки.
#
# После действия обновляет таблетку сигналом RTMIN+7 (см. config.jsonc).

set -u

notify() {
    command -v notify-send >/dev/null 2>&1 && notify-send -a "Сеть" "$1" "${2:-}"
}

refresh_bar() {
    pkill -RTMIN+7 -x waybar 2>/dev/null || true
}

if ! command -v nmcli >/dev/null 2>&1; then
    notify "NetworkManager не установлен" "Нужен пакет networkmanager"
    exit 0
fi

if ! command -v rofi >/dev/null 2>&1; then
    notify "Не найден rofi" "Меню сети открывается через rofi"
    exit 0
fi

# Краткое состояние для шапки меню.
status="$(
    nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device status 2>/dev/null \
        | awk -F: '$2 != "loopback" {
              if ($3 == "connected") print "● " $1 " — " $4;
              else if ($3 == "disconnected") print "○ " $1 " (" $2 ")";
          }'
)"
wifi_radio="$(nmcli radio wifi 2>/dev/null || printf 'unknown')"

entries=()

# Активные подключения: можно отключить.
while IFS=: read -r name type device; do
    [ -n "${device:-}" ] || continue
    [ "$type" = "loopback" ] && continue
    entries+=("disconnect:${device}"$'\t'"Отключить: ${name} (${device})")
done < <(nmcli -t -f NAME,TYPE,DEVICE connection show --active 2>/dev/null)

# Wi-Fi вкл/выкл — только если в системе есть Wi-Fi-адаптер.
has_wifi="false"
if nmcli -t -f DEVICE,TYPE device status 2>/dev/null | awk -F: '$2 == "wifi" { found=1 } END { exit found ? 0 : 1 }'; then
    has_wifi="true"
    if [ "$wifi_radio" = "enabled" ]; then
        entries+=("radio:off"$'\t'"Выключить Wi-Fi")
    else
        entries+=("radio:on"$'\t'"Включить Wi-Fi")
    fi
fi

# Видимые Wi-Fi сети (только когда радио включено).
if [ "$has_wifi" = "true" ] && [ "$wifi_radio" = "enabled" ]; then
    declare -A seen=()
    while IFS=: read -r in_use ssid signal security; do
        # nmcli экранирует двоеточия в SSID как \:
        ssid="${ssid//\\:/:}"
        ssid="${ssid//\\\\/\\}"
        [ -n "$ssid" ] || continue
        [ -n "${seen[$ssid]:-}" ] && continue
        seen["$ssid"]=1

        mark="  "
        [ "$in_use" = "*" ] && mark="● "
        lock=""
        [ -n "${security:-}" ] && [ "$security" != "--" ] && lock=" 󰌾"
        entries+=("connect:${ssid}"$'\t'"${mark}${ssid}   ${signal}%${lock}")
    done < <(nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY device wifi list --rescan no 2>/dev/null)

    entries+=("hidden"$'\t'"Подключиться к скрытой сети…")
fi

entries+=("settings"$'\t'"Настройки сети…")

if [ "${#entries[@]}" -eq 0 ]; then
    exit 0
fi

choice="$(
    printf '%s\n' "${entries[@]}" \
        | rofi -dmenu -i -p "Сеть" -no-custom -mesg "$status" \
            -display-columns 2 -display-column-separator $'\t'
)" || exit 0

[ -n "$choice" ] || exit 0
value="${choice%%$'\t'*}"

connect_wifi() {
    local ssid="$1"
    local password=""

    # Сначала пробуем сохранённый профиль или открытую сеть.
    if nmcli --wait 15 device wifi connect "$ssid" </dev/null >/dev/null 2>&1; then
        notify "Подключено" "$ssid"
        return 0
    fi

    password="$(rofi -dmenu -password -p "Пароль: $ssid" -mesg "Сеть: $ssid")" || return 1
    [ -n "$password" ] || return 1

    if nmcli --wait 30 device wifi connect "$ssid" password "$password" </dev/null >/dev/null 2>&1; then
        notify "Подключено" "$ssid"
    else
        notify "Не удалось подключиться" "$ssid"
        return 1
    fi
}

connect_hidden() {
    local ssid password
    ssid="$(rofi -dmenu -p "Имя скрытой сети" -mesg "Введите SSID")" || return 1
    [ -n "$ssid" ] || return 1
    password="$(rofi -dmenu -password -p "Пароль: $ssid")" || return 1

    if [ -n "$password" ]; then
        nmcli --wait 30 device wifi connect "$ssid" password "$password" hidden yes \
            </dev/null >/dev/null 2>&1 \
            && notify "Подключено" "$ssid" \
            || notify "Не удалось подключиться" "$ssid"
    else
        nmcli --wait 30 device wifi connect "$ssid" hidden yes \
            </dev/null >/dev/null 2>&1 \
            && notify "Подключено" "$ssid" \
            || notify "Не удалось подключиться" "$ssid"
    fi
}

case "$value" in
    disconnect:*)
        device="${value#disconnect:}"
        nmcli device disconnect "$device" >/dev/null 2>&1 \
            && notify "Отключено" "$device" \
            || notify "Не удалось отключить" "$device"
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
        connect_wifi "${value#connect:}"
        ;;
    hidden)
        connect_hidden
        ;;
    settings)
        nm-connection-editor >/dev/null 2>&1 &
        ;;
esac

refresh_bar

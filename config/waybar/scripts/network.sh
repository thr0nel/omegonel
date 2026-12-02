#!/usr/bin/env bash
# ~/.config/waybar/scripts/network.sh
#
# Индикатор сети: иконка Wi-Fi, кабеля или «нет сети».
# Печатает JSON для скриптов/панелей, которым нужно состояние сети.
#
# В Waybar отдельной таблетки сети больше нет: индикатор и меню
# объединены в центр управления (custom/control → controlcenter).

set -u

# Nerd Font: Wi-Fi, Ethernet, Wi-Fi off.
ICON_WIFI=$'\U000F0928'
ICON_ETH=$'\U000F0200'
ICON_OFF=$'\U000F092B'

if ! command -v nmcli >/dev/null 2>&1; then
    jq -cn \
        --arg text "$ICON_OFF" \
        --arg class "off" \
        --arg tooltip $'NetworkManager (nmcli) не установлен\nЛКМ — открыть меню сети' \
        '{text: $text, class: $class, tooltip: $tooltip}'
    exit 0
fi

devices="$(nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device status 2>/dev/null || true)"

# Кабель приоритетнее Wi-Fi: если подключены оба, показываем провод.
ethernet="$(printf '%s\n' "$devices" | awk -F: '$2 == "ethernet" && $3 == "connected" { print; exit }')"
wifi="$(printf '%s\n' "$devices" | awk -F: '$2 == "wifi" && $3 == "connected" { print; exit }')"

if [ -n "$ethernet" ]; then
    icon="$ICON_ETH"
    class="ethernet"
elif [ -n "$wifi" ]; then
    icon="$ICON_WIFI"
    class="wifi"
else
    icon="$ICON_OFF"
    class="off"
fi

# Подробности для подсказки: устройства и активные подключения.
tooltip=""
while IFS=: read -r device type state connection; do
    [ -n "${device:-}" ] || continue
    [ "$type" = "loopback" ] && continue
    if [ -n "${connection:-}" ]; then
        tooltip+="${device} (${type}): ${connection} — ${state}"$'\n'
    else
        tooltip+="${device} (${type}): ${state}"$'\n'
    fi
done <<< "$devices"

# Для Wi-Fi добавляем SSID и уровень сигнала.
if [ -n "$wifi" ]; then
    wifi_info="$(nmcli -t -f IN-USE,SSID,SIGNAL device wifi list 2>/dev/null \
        | awk -F: '$1 == "*" { print $2 " — " $3 "%"; exit }')"
    [ -n "$wifi_info" ] && tooltip+="Wi-Fi: ${wifi_info}"$'\n'
fi

if [ "$class" = "off" ]; then
    if nmcli radio wifi 2>/dev/null | grep -qx enabled; then
        tooltip+="Wi-Fi включён, но подключения нет"
    else
        tooltip+="Wi-Fi выключен, кабель не подключён"
    fi
    tooltip+=$'\n'
fi

tooltip+=$'\nЛКМ — управление сетью'

jq -cn \
    --arg text "$icon" \
    --arg class "$class" \
    --arg tooltip "$tooltip" \
    '{text: $text, class: $class, tooltip: $tooltip}'

#!/usr/bin/env bash
# ~/.config/waybar/scripts/modem.sh
#
# Сотовая связь для Waybar и центра управления Quickshell.
# Без sudo: mmcli работает через polkit, nmcli — от пользователя.
#
# Режимы:
#   modem.sh            — JSON для Waybar (текст / тултип / класс)
#   modem.sh waybar     — то же самое
#   modem.sh status     — JSON статуса для карточки Quickshell
#   modem.sh on|off|toggle — включить/выключить WWAN-радио
set -u

ICON_CELL_1='󰢼'      # signal_cellular_1
ICON_CELL_2='󰢽'      # signal_cellular_2
ICON_CELL_3='󰢾'      # signal_cellular_3
ICON_CELL_OUTLINE='󰢿' # signal_cellular_outline
ICON_TECH_2G='󰜒'     # signal_2g
ICON_TECH_3G='󰜓'     # signal_3g
ICON_TECH_4G='󰜔'     # signal_4g
ICON_OFF='󰞃'         # signal_off

refresh_waybar() {
    pkill -RTMIN+10 -x waybar 2>/dev/null || true
}

do_radio() {
    local state="${1:-}" cur
    case "$state" in
        on|off) ;;
        toggle)
            cur="$(nmcli radio wwan 2>/dev/null | tr -d '[:space:]')"
            if [ "$cur" = "enabled" ]; then state="off"; else state="on"; fi
            ;;
        *) return 2 ;;
    esac

    # Основной путь — NetworkManager (через polkit активному пользователю).
    if command -v nmcli >/dev/null 2>&1 && nmcli radio wwan "$state" >/dev/null 2>&1; then
        refresh_waybar
        return 0
    fi
    # Резерв — напрямую ModemManager (тоже через polkit).
    if command -v mmcli >/dev/null 2>&1; then
        if [ "$state" = "on" ]; then
            timeout 8 mmcli -m any --enable >/dev/null 2>&1 && { refresh_waybar; return 0; }
        else
            timeout 8 mmcli -m any --disable >/dev/null 2>&1 && { refresh_waybar; return 0; }
        fi
    fi
    return 1
}

case "${1:-waybar}" in
    on|off|toggle)
        do_radio "$1"
        exit $?
        ;;
    waybar|status) ;;
    *)
        echo "usage: $0 [waybar|status|on|off|toggle]" >&2
        exit 2
        ;;
esac
mode="${1:-waybar}"

present=0
signal=""
access_tech=""
operator=""
mm_state=""
power_state=""
pkt_state=""
registration=""

if command -v mmcli >/dev/null 2>&1; then
    mm_out="$(timeout 4 mmcli -m any 2>/dev/null || true)"
    # mmcli может добавлять ANSI-цвета (например, в state: connected).
    mm_out="$(printf '%s' "$mm_out" | sed $'s/\x1b\\[[0-9;]*[A-Za-z]//g')"
    if printf '%s' "$mm_out" | grep -q '/Modem/'; then
        present=1
        signal="$(printf '%s\n' "$mm_out" | sed -n 's/.*signal quality:[[:space:]]*\([0-9][0-9]*\)%.*/\1/p' | head -n 1)"
        access_tech="$(printf '%s\n' "$mm_out" | sed -n 's/.*access tech:[[:space:]]*//p' | head -n 1 | tr -d '\r')"
        operator="$(printf '%s\n' "$mm_out" | sed -n 's/.*operator name:[[:space:]]*//p' | head -n 1 | tr -d '\r')"
        mm_state="$(printf '%s\n' "$mm_out" | sed -n 's/^[[:space:]]*|[[:space:]]*state:[[:space:]]*//p' | head -n 1 | tr -d '\r')"
        power_state="$(printf '%s\n' "$mm_out" | sed -n 's/.*power state:[[:space:]]*//p' | head -n 1 | tr -d '\r')"
        pkt_state="$(printf '%s\n' "$mm_out" | sed -n 's/.*packet service state:[[:space:]]*//p' | head -n 1 | tr -d '\r')"
        registration="$(printf '%s\n' "$mm_out" | sed -n 's/.*registration:[[:space:]]*//p' | head -n 1 | tr -d '\r')"
    fi
fi

# NetworkManager: gsm-устройство, активное подключение, состояние WWAN-радио.
radio_wwan=""
gsm_dev=""
gsm_state=""
gsm_conn=""
if command -v nmcli >/dev/null 2>&1; then
    radio_wwan="$(nmcli radio wwan 2>/dev/null | tr -d '[:space:]')"
    gsm_line="$(nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device status 2>/dev/null \
        | awk -F: '$2 == "gsm" { print; exit }')"
    if [ -n "$gsm_line" ]; then
        gsm_dev="$(printf '%s' "$gsm_line" | cut -d: -f1)"
        gsm_state="$(printf '%s' "$gsm_line" | cut -d: -f3)"
        gsm_conn="$(printf '%s' "$gsm_line" | cut -d: -f4-)"
    fi
fi

# Fallback: mmcli недоступен/пуст, но NetworkManager видит gsm-устройство.
if [ "$present" -ne 1 ] && [ -n "$gsm_dev" ]; then
    present=1
    mm_state="$gsm_state"
fi
if [ -z "$operator" ] && [ -n "$gsm_conn" ]; then
    operator="$gsm_conn"
fi

case "$signal" in
    ''|*[!0-9]*) signal="" ;;
esac

tech=""
tech_key=""
if [ -n "$access_tech" ]; then
    at_first="$(printf '%s' "$access_tech" | tr '[:upper:]' '[:lower:]' \
        | awk -F'[, /]+' '{ print $1 }')"
    case "$at_first" in
        lte|4g) tech="LTE"; tech_key="lte" ;;
        umts|hspa*|hsupa|hsdpa|wcdma) tech="3G"; tech_key="mobile-3g" ;;
        gsm|gprs|edge|2g) tech="2G"; tech_key="mobile-2g" ;;
        '') ;;
        *)
            tech="$(printf '%s' "$at_first" | tr '[:lower:]' '[:upper:]')"
            tech_key="$at_first"
            ;;
    esac
fi

connected=false
case "${gsm_state:-}" in
    connected*) connected=true ;;
esac
if [ "$connected" != true ] && [ -z "$gsm_state" ] \
    && ip -brief addr show rmnet_ipa0 2>/dev/null \
        | grep -qE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/'; then
    connected=true
fi

enabled=false
if [ "$present" -eq 1 ]; then
    if [ "$radio_wwan" = "disabled" ]; then
        enabled=false
    elif [ "$power_state" = "off" ] || [ "$power_state" = "disabled" ]; then
        enabled=false
    elif [ -n "$radio_wwan" ]; then
        enabled=true
    elif [ "$power_state" = "on" ] || [ "$power_state" = "low" ]; then
        enabled=true
    elif [ -z "$power_state" ] && [ -n "$gsm_dev" ]; then
        enabled=true
    fi
fi

sig_icon="$ICON_CELL_OUTLINE"
if [ -n "$signal" ]; then
    if [ "$signal" -ge 75 ]; then
        sig_icon="$ICON_CELL_3"
    elif [ "$signal" -ge 45 ]; then
        sig_icon="$ICON_CELL_2"
    elif [ "$signal" -gt 0 ]; then
        sig_icon="$ICON_CELL_1"
    fi
fi

tech_icon="$ICON_OFF"
case "$tech_key" in
    lte) tech_icon="$ICON_TECH_4G" ;;
    mobile-3g) tech_icon="$ICON_TECH_3G" ;;
    mobile-2g) tech_icon="$ICON_TECH_2G" ;;
esac

if [ "$present" -ne 1 ]; then
    status_text="Модем не найден"
elif [ "$enabled" != true ]; then
    status_text="Мобильные данные выключены"
else
    status_text=""
    if [ -n "$operator" ]; then status_text+="$operator"; fi
    if [ -n "$tech" ]; then
        [ -n "$status_text" ] && status_text+=" · "
        status_text+="$tech"
    fi
    if [ -n "$signal" ]; then
        [ -n "$status_text" ] && status_text+=" · "
        status_text+="${signal}%"
    fi
    if [ "$connected" = true ]; then
        [ -n "$status_text" ] && status_text+=" · "
        status_text+="подключено"
    elif [ -n "$mm_state" ]; then
        [ -n "$status_text" ] && status_text+=" · "
        if [ "$mm_state" = "registered" ]; then
            status_text+="нет передачи данных"
        else
            status_text+="$mm_state"
        fi
    else
        [ -n "$status_text" ] && status_text+=" · "
        status_text+="нет подключения"
    fi
fi

present_bool=false
[ "$present" -eq 1 ] && present_bool=true
enabled_bool=false
[ "$enabled" = true ] && enabled_bool=true
connected_bool=false
[ "$connected" = true ] && connected_bool=true
signal_json="null"
[ -n "$signal" ] && signal_json="$signal"

if [ "$mode" = "status" ]; then
    jq -cn \
        --argjson present "$present_bool" \
        --argjson enabled "$enabled_bool" \
        --argjson connected "$connected_bool" \
        --argjson signal "$signal_json" \
        --arg operator "$operator" \
        --arg tech "$tech" \
        --arg access_tech "$access_tech" \
        --arg state "$mm_state" \
        --arg power_state "$power_state" \
        --arg packet_state "$pkt_state" \
        --arg registration "$registration" \
        --arg connection "$gsm_conn" \
        --arg device "$gsm_dev" \
        --arg radio "$radio_wwan" \
        --arg status "$status_text" \
        '{present: $present, enabled: $enabled, connected: $connected,
          signal: $signal, operator: $operator, tech: $tech,
          access_tech: $access_tech, state: $state, power_state: $power_state,
          packet_state: $packet_state, registration: $registration,
          connection: $connection, device: $device, radio: $radio,
          status: $status}'
    exit 0
fi

# --- JSON для Waybar ---
if [ "$present" -ne 1 ]; then
    jq -cn '{text: "", tooltip: "", class: "empty"}'
    exit 0
fi

text=""
class=""
if [ "$enabled" != true ]; then
    text="$ICON_OFF"
    class="off"
else
    if [ -n "$signal" ]; then
        text="$sig_icon"
    elif [ -n "$tech_key" ]; then
        text="$tech_icon"
    else
        text="$ICON_CELL_OUTLINE"
    fi
    [ -n "$tech" ] && text+=" $tech"
    [ -n "$signal" ] && text+=" ${signal}%"
    [ -n "$operator" ] && text+=" · $operator"
    if [ -z "$tech" ] && [ -z "$signal" ] && [ -z "$operator" ]; then
        text="$ICON_CELL_OUTLINE Поиск…"
    fi
    if [ -n "$tech_key" ]; then
        class="$tech_key"
    elif [ "$connected" = true ]; then
        class="connected"
    else
        class="idle"
    fi
fi

tooltip=""
if [ "$enabled" != true ]; then
    tooltip="Мобильные данные выключены"$'\n'
else
    [ -n "$operator" ] && tooltip+="Оператор: $operator"$'\n'
    if [ -n "$tech" ]; then
        tooltip+="Сеть: $tech"
        [ -n "$access_tech" ] && tooltip+=" ($access_tech)"
        tooltip+=$'\n'
    fi
    [ -n "$signal" ] && tooltip+="Сигнал: ${signal}%"$'\n'
    if [ -n "$mm_state" ]; then
        tooltip+="Модем: $mm_state"
        [ -n "$power_state" ] && tooltip+=", питание: $power_state"
        tooltip+=$'\n'
    fi
fi
if [ -n "$gsm_dev" ]; then
    if [ "$connected" = true ]; then
        tooltip+="Данные: подключено"
        [ -n "$gsm_conn" ] && tooltip+=" ($gsm_conn)"
        tooltip+=" [$gsm_dev]"$'\n'
    else
        tooltip+="Данные: не подключены [$gsm_dev]"$'\n'
    fi
fi
tooltip+="ЛКМ — открыть центр управления"

jq -cn \
    --arg text "$text" \
    --arg tooltip "$tooltip" \
    --arg class "$class" \
    '{text: $text, tooltip: $tooltip, class: $class}'

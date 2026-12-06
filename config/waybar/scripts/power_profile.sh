#!/usr/bin/env bash
# ============================================================================
#  power_profile.sh — режим производительности ноутбука в Waybar
# ============================================================================
#  Тихий / баланс / производительный. Работает через power-profiles-daemon
#  (D-Bus, без sudo), который установщик ставит на ноутбуки. На десктопе
#  без platform_profile модуль скрывается (class=empty).
#
#  Вызовы:
#      power_profile.sh            JSON для Waybar (текущий профиль)
#      power_profile.sh menu       rofi-меню выбора
#      power_profile.sh cycle      следующий профиль
#      power_profile.sh prev       предыдущий профиль
#      power_profile.sh set quiet|balanced|performance
#      power_profile.sh status     текстом (для отладки)
#
#  Переменные:
#      POWER_PROFILE_FORCE=1       показать модуль и без батареи (отладка)
# ============================================================================
set -uo pipefail

have() { command -v "$1" >/dev/null 2>&1; }

is_laptop() {
    [[ "${POWER_PROFILE_FORCE:-0}" == "1" ]] && return 0
    case "$(cat /sys/class/dmi/id/chassis_type 2>/dev/null || true)" in
        8|9|10|14|30|31|32) return 0 ;;
    esac
    compgen -G "/sys/class/power_supply/BAT*" >/dev/null 2>&1
}

backend() {
    if have powerprofilesctl; then
        echo ppd
        return 0
    fi
    # На некоторых машинах platform_profile доступен на запись пользователю.
    if [[ -w /sys/firmware/acpi/platform_profile ]]; then
        echo sysfs
        return 0
    fi
    # ASUS-ноутбук без PPD: asusd умеет менять platform_profile через D-Bus.
    if have asusctl; then
        echo asusctl
        return 0
    fi
    echo none
}

normalize() {
    case "${1,,}" in
        power-saver|quiet|low-power|lowpower|low|тихий|тихо) printf 'quiet\n' ;;
        balanced|normal|auto|баланс)                printf 'balanced\n' ;;
        performance|perf|boost|производительный|произв) printf 'performance\n' ;;
        *) printf '\n' ;;
    esac
}

get_current() {
    local raw
    case "$(backend)" in
        ppd) raw="$(powerprofilesctl get 2>/dev/null || true)" ;;
        sysfs) raw="$(cat /sys/firmware/acpi/platform_profile 2>/dev/null || true)" ;;
        asusctl)
            raw="$(asusctl profile get 2>/dev/null | sed -n 's/^Active profile: *//p' | head -n1)"
            ;;
        *) raw="" ;;
    esac
    normalize "$raw"
}

label() {
    case "$1" in
        quiet)       printf 'тихий' ;;
        balanced)    printf 'баланс' ;;
        performance) printf 'произв' ;;
        *)           printf '' ;;
    esac
}

exists() {
    [[ "$(backend)" != none ]] && is_laptop
}

json_empty() {
    printf '{"text":"","class":"empty","tooltip":""}\n'
}

show_json() {
    local profile text tooltip
    profile="$(get_current)"
    if [[ -z "$profile" ]]; then
        json_empty
        return 0
    fi
    text="$(label "$profile")"
    tooltip="Режим: $text\\nЛКМ — выбрать, ПКМ — следующий, колесо — переключение"
    printf '{"text":"%s","class":"%s","tooltip":"%s"}\n' "$text" "$profile" "$tooltip"
}

set_profile() {
    local want="$1" raw
    case "$(backend)" in
        ppd)
            case "$want" in
                quiet)       raw=power-saver ;;
                balanced)    raw=balanced ;;
                performance) raw=performance ;;
                *) return 1 ;;
            esac
            powerprofilesctl set "$raw" >/dev/null 2>&1 || return 1
            ;;
        sysfs)
            case "$want" in
                quiet)       raw=quiet ;;
                balanced)    raw=balanced ;;
                performance) raw=performance ;;
                *) return 1 ;;
            esac
            printf '%s\n' "$raw" > /sys/firmware/acpi/platform_profile 2>/dev/null || return 1
            ;;
        asusctl)
            case "$want" in
                quiet)       raw=Quiet ;;
                balanced)    raw=Balanced ;;
                performance) raw=Performance ;;
                *) return 1 ;;
            esac
            asusctl profile set "$raw" >/dev/null 2>&1 || return 1
            ;;
        *)
            return 1
            ;;
    esac
    # Разбудить Waybar сразу, не ждать interval.
    if have pkill; then
        pkill -RTMIN+7 -x waybar 2>/dev/null || true
    fi
    return 0
}

order_next() {
    case "$1" in
        quiet)       echo balanced ;;
        balanced)    echo performance ;;
        performance) echo quiet ;;
        *)           echo balanced ;;
    esac
}

order_prev() {
    case "$1" in
        quiet)       echo performance ;;
        balanced)    echo quiet ;;
        performance) echo balanced ;;
        *)           echo balanced ;;
    esac
}

menu() {
    local current choice selected in_menu
    current="$(get_current)"
    if ! have rofi; then
        choice="$(order_next "$current")"
        set_profile "$choice" || exit 1
        return 0
    fi

    # Текущий режим — первой строкой, чтобы rofi сразу подсвечивал его.
    in_menu="$(printf '%s\n' 'тихий' 'баланс' 'производительный')"
    case "$current" in
        quiet)       in_menu="$(printf '%s\n' 'тихий' 'баланс' 'производительный')" ;;
        balanced)    in_menu="$(printf '%s\n' 'баланс' 'производительный' 'тихий')" ;;
        performance) in_menu="$(printf '%s\n' 'производительный' 'тихий' 'баланс')" ;;
    esac
    choice="$(printf '%s\n' "$in_menu" \
        | rofi -dmenu -i -p "Режим производительности" -selected-row 0 2>/dev/null)" || return 0
    case "$choice" in
        тихий)       selected=quiet ;;
        баланс)      selected=balanced ;;
        производительный) selected=performance ;;
        *) return 0 ;;
    esac
    set_profile "$selected" || exit 1
}

usage() {
    sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'
}

main() {
    local action="${1:-show}" target

    case "$action" in
        show|"")        show_json ;;
        status)
            if ! exists; then
                echo "режим производительности: недоступен (не ноутбук или нет power-profiles-daemon)"
                exit 0
            fi
            echo "backend: $(backend)"
            echo "профиль: $(get_current)"
            ;;
        menu)           exists || { json_empty; return 0; }; menu ;;
        cycle|next)
            exists || { json_empty; return 0; }
            target="$(order_next "$(get_current)")"
            set_profile "$target" || exit 1
            ;;
        prev)
            exists || { json_empty; return 0; }
            target="$(order_prev "$(get_current)")"
            set_profile "$target" || exit 1
            ;;
        set)
            target="$(normalize "${2:-}")"
            [[ -n "$target" ]] || { echo "power_profile: профиль quiet|balanced|performance" >&2; exit 2; }
            set_profile "$target" || { echo "power_profile: не удалось переключить режим" >&2; exit 1; }
            ;;
        -h|--help|help)
            usage
            ;;
        *)
            usage >&2
            exit 2
            ;;
    esac
}

main "$@"

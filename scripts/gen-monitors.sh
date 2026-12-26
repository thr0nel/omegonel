#!/usr/bin/env bash
# ============================================================================
#  gen-monitors.sh — собрать ~/.config/hypr/monitors.lua из текущей сессии
# ============================================================================
#  Использование:
#      ./scripts/gen-monitors.sh                 # в ~/.config/hypr/monitors.lua
#      ./scripts/gen-monitors.sh --stdout        # напечатать, не писать файл
#      ./scripts/gen-monitors.sh --output FILE   # другой путь
#      ./scripts/gen-monitors.sh --default       # универсальный вариант
#
#  Hyprland должен быть запущен (нужен `hyprctl monitors -j`). Если его нет,
#  скрипт пишет безопасный универсальный конфиг.
# ============================================================================
set -euo pipefail

OUT="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/monitors.lua"
MODE=auto

while (($#)); do
    case "$1" in
        --stdout) MODE=stdout ;;
        --default) MODE=default ;;
        --output)
            shift
            [[ $# -gt 0 ]] || { echo "gen-monitors: --output требует путь" >&2; exit 2; }
            OUT="$1"
            ;;
        -h|--help)
            sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "gen-monitors: неизвестный аргумент: $1" >&2
            exit 2
            ;;
    esac
    shift
done

default_config() {
    # На ноутбуке панель часто HiDPI: Hyprland умеет scale = "auto" по PPI.
    # На десктопе оставляем 1, чтобы не менять привычный размер интерфейса.
    local laptop=0 mobile=0 scale='1' extra=''
    local transform="${OMEGONEL_MOBILE_TRANSFORM:-3}"
    local cfg_scale='' cfg_transform=''
    if [[ -r "$HOME/.config/omegonel/mobile.conf" ]]; then
        # shellcheck disable=SC1090
        . "$HOME/.config/omegonel/mobile.conf"
        cfg_scale="${SCALE:-}"
        cfg_transform="${TRANSFORM:-}"
    fi
    case "$(uname -m 2>/dev/null)" in aarch64|arm64) mobile=1 ;; esac
    case "$(cat /sys/class/dmi/id/chassis_type 2>/dev/null || true)" in
        8|9|10|14|30|31|32) laptop=1 ;;
    esac
    if compgen -G "/sys/class/power_supply/BAT*" >/dev/null; then
        laptop=1
    fi
    if (( mobile )); then
        # Телефон: панель обычно 1080x2340; логический landscape после transform.
        scale="${cfg_scale:-1.5}"
        transform="${cfg_transform:-$transform}"
        [[ "$transform" =~ ^[0-7]$ ]] && (( transform != 0 )) && extra=$',\n\ttransform = '"$transform"
    elif (( laptop )); then
        scale='"auto"'
    fi

    cat <<EOF
-- Универсальный вариант: Hyprland сам выберет preferred-режим.
-- $( (( mobile )) && echo 'Телефон: scale=1.5 + transform (OMEGONEL_MOBILE_TRANSFORM).' || { (( laptop )) && echo 'Ноутбук: scale=auto подбирает масштаб по PPI.' || echo 'Десктоп: scale=1.'; } )
hl.monitor({
	output = "",
	mode = "preferred",
	position = "auto",
	scale = $scale$extra,
})
EOF
}

# Телефон: transform/scale берём из ~/.config/omegonel/mobile.conf, а не из
# текущей сессии. Иначе после смены конфига/релоада можно зашить в monitors.lua
# уже повёрнутый/немасштабированный режим (экран станет вертикальным).
mobile_host=0
case "$(uname -m 2>/dev/null)" in aarch64|arm64) mobile_host=1 ;; esac

generated=""
if (( mobile_host )); then
    generated="$(default_config)"
elif [[ "$MODE" != default ]] && command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    monitors_json="$(timeout 3 hyprctl monitors -j 2>/dev/null || true)"
    if [[ -n "$monitors_json" && "$monitors_json" != "[]" ]]; then
        generated="$(jq -r '
            .[] |
            select((.disabled // false) == false) |
            select((.width // 0) > 0 and (.height // 0) > 0) |
            "hl.monitor({\n" +
            "\toutput = \"" + .name + "\",\n" +
            "\tmode = \"" + (.width|tostring) + "x" + (.height|tostring) + "@" + (.refreshRate|tostring) + "\",\n" +
            "\tposition = \"" + (.x|tostring) + "x" + (.y|tostring) + "\",\n" +
            "\tscale = " + (.scale|tostring) +
            (if ((.transform // 0) != 0) then ",\n\ttransform = " + (.transform|tostring) else "" end) +
            "\n})"
        ' <<<"$monitors_json" 2>/dev/null | awk '
            /^hl\.monitor\(\{$/ { if (seen++) print "" }
            { print }
        ' || true)"
        # Не принимаем частичный вывод jq (например, если схема изменилась).
        if ! grep -q '^})$' <<<"$generated"; then
            generated=""
        fi
    fi
fi

if [[ -z "$generated" ]]; then
    generated="$(default_config)"
fi

header='-- ============================================================================
--  Список мониторов
--  Сгенерировано gen-monitors.sh; пересобрать: omegonel monitors
-- ============================================================================
'

body="${header}
${generated}"

if [[ "$MODE" == stdout ]]; then
    printf '%s\n' "$body"
    exit 0
fi

mkdir -p "$(dirname "$OUT")"
tmp="$(mktemp "$OUT.XXXXXX")"
printf '%s\n' "$body" >"$tmp"
mv -f "$tmp" "$OUT"
printf 'gen-monitors: записано %s\n' "$OUT" >&2

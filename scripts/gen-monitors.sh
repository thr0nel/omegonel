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
    cat <<'EOF'
-- Универсальный вариант: Hyprland сам выберет preferred-режим.
hl.monitor({
	output = "",
	mode = "preferred",
	position = "auto",
	scale = 1,
})
EOF
}

generated=""
if [[ "$MODE" != default ]] && command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    monitors_json="$(timeout 3 hyprctl monitors -j 2>/dev/null || true)"
    if [[ -n "$monitors_json" && "$monitors_json" != "[]" ]]; then
        generated="$(jq -r '
            .[] |
            "hl.monitor({",
            "\toutput = \"" + .name + "\",",
            "\tmode = \"" + (.width|tostring) + "x" + (.height|tostring) + "@" + (.refreshRate|tostring) + "\",",
            "\tposition = \"" + (.x|tostring) + "x" + (.y|tostring) + "\",",
            "\tscale = " + (.scale|tostring),
            "})"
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

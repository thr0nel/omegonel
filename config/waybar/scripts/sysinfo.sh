#!/usr/bin/env bash
# ~/.config/waybar/scripts/sysinfo.sh
#
# Единый индикатор нагрузки для Waybar.
#
# Компактный режим (по умолчанию): маленькая таблетка с одним параметром —
# CPU или GPU, в зависимости от того, что нагружено сильнее.
# Полный режим: CPU, GPU, RAM и температура.
#
# Режим переключается скриптом sysinfo_toggle.sh (ЛКМ по таблетке
# или Super+Home, см. ~/.config/hypr/hyprland.lua).

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=gpu-common.sh
. "$SCRIPT_DIR/gpu-common.sh"

STATE_DIR="${XDG_RUNTIME_DIR:-/tmp}/waybar-sysinfo"
STATE_FILE="$STATE_DIR/mode"
CPU_PREV_FILE="$STATE_DIR/cpu_prev"
CPU_LAST_FILE="$STATE_DIR/cpu_last"
mkdir -p "$STATE_DIR"

mode="$(cat "$STATE_FILE" 2>/dev/null || printf 'compact')"
[ "$mode" = "full" ] || mode="compact"

# Иконки Nerd Font: CPU, GPU, RAM, термометр
ICON_CPU=$'\U000F035B'
ICON_GPU=$'\U000F0FB2'
ICON_MEM=$'\uEFC5'
ICON_TEMP=$'\U000F050F'

# Цвета температуры в полном режиме.
# Пороги можно подкрутить под своё железо:
#   ниже TEMP_COLD_C  — синий (прохладно)
#   TEMP_COLD_C..TEMP_HOT_C — белый (норма)
#   TEMP_HOT_C и выше — красный (высокая)
TEMP_COLD_C=55
TEMP_HOT_C=75
TEMP_COLOR_COLD="#89b4fa"
TEMP_COLOR_NORMAL="#ffffff"
TEMP_COLOR_HOT="#ff5555"

# ---------------------------------------------------------------- CPU -------
cpu_usage() {
    local fields total=0 i idle ptotal=0 pidle=0 dtotal didle pct
    read -r -a fields < /proc/stat

    for i in "${fields[@]:1}"; do
        total=$((total + i))
    done
    # idle + iowait
    idle=$((fields[4] + fields[5]))

    if [ -f "$CPU_PREV_FILE" ]; then
        read -r ptotal pidle < "$CPU_PREV_FILE" 2>/dev/null || {
            ptotal=0
            pidle=0
        }
    fi

    dtotal=$((total - ptotal))
    didle=$((idle - pidle))

    if [ "$ptotal" -eq 0 ] && [ "$total" -gt 0 ]; then
        # Первый запуск — средняя загрузка с момента старта системы
        pct=$(((100 * (total - idle) + total / 2) / total))
        printf '%s\n' "$pct" > "$CPU_LAST_FILE"
    elif [ "$dtotal" -ge 300 ]; then
        pct=$(((100 * (dtotal - didle) + dtotal / 2) / dtotal))
        printf '%s\n' "$pct" > "$CPU_LAST_FILE"
    else
        # Замер был слишком коротким (например, модуль обновили по сигналу
        # сразу после планового обновления) — не прыгаем, берём прошлое.
        pct="$(cat "$CPU_LAST_FILE" 2>/dev/null || printf '0')"
    fi
    [ -n "$pct" ] || pct=0

    printf '%s %s\n' "$total" "$idle" > "$CPU_PREV_FILE"
    printf '%s\n' "$pct"
}

cpu_pct="$(cpu_usage)"

# ---------------------------------------------------------------- GPU -------
# AMD (amdgpu) читается напрямую из sysfs — это самый дешёвый способ.
# Для NVIDIA используется nvidia-smi, для Intel/прочих — nvtop, если есть.
GPU_CACHE="$STATE_DIR/gpu_pct"
GPU_TTL=5   # секунд: waybar дергает скрипт раз в секунду, GPU — раз в 5 с

gpu_pct=""
if [ -f "$GPU_CACHE" ]; then
    now=$(date +%s)
    mtime=$(stat -c %Y "$GPU_CACHE" 2>/dev/null || echo 0)
    if [ $((now - mtime)) -lt "$GPU_TTL" ]; then
        gpu_pct="$(cat "$GPU_CACHE" 2>/dev/null)"
    fi
fi
if [ -z "$gpu_pct" ]; then
    gpu_pct="$(gpu_busy 2>/dev/null || true)"
    [ -n "$gpu_pct" ] && printf '%s\n' "$gpu_pct" > "$GPU_CACHE"
fi
[ -n "$gpu_pct" ] || gpu_pct=0

# ---------------------------------------------------------------- RAM -------
read -r mem_total mem_avail < <(
    awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2} END{print t, a}' /proc/meminfo
)
mem_pct=$(((100 * (mem_total - mem_avail) + mem_total / 2) / mem_total))
mem_used="$(awk -v t="$mem_total" -v a="$mem_avail" 'BEGIN{printf "%.1f", (t-a)/1048576}')"
mem_total_gib="$(awk -v t="$mem_total" 'BEGIN{printf "%.1f", t/1048576}')"

# ---------------------------------------------------------- TEMPERATURE -----
temp=""
for hw in /sys/class/hwmon/hwmon*; do
    [ -e "$hw" ] || continue
    case "$(cat "$hw/name" 2>/dev/null)" in
        k10temp | coretemp | zenpower)
            if [ -r "$hw/temp1_input" ]; then
                t="$(cat "$hw/temp1_input" 2>/dev/null)" || t=""
                if [ -n "$t" ]; then
                    temp=$((t / 1000))
                    break
                fi
            fi
            ;;
    esac
done
# Резервный вариант на случай нестандартного имени сенсора
if [ -z "$temp" ] && [ -r /sys/class/hwmon/hwmon5/temp1_input ]; then
    temp=$(($(cat /sys/class/hwmon/hwmon5/temp1_input) / 1000))
fi
[ -n "$temp" ] || temp="--"

# Температура GPU — показываем в подсказке; на AMD берётся из hwmon amdgpu.
gpu_t="$(gpu_temp 2>/dev/null || true)"
[ -n "$gpu_t" ] || gpu_t="--"

# Цвет иконки и текста температуры
if [[ "$temp" =~ ^-?[0-9]+$ ]] && [ "$temp" -ge "$TEMP_HOT_C" ]; then
    temp_color="$TEMP_COLOR_HOT"
elif [[ "$temp" =~ ^-?[0-9]+$ ]] && [ "$temp" -le "$TEMP_COLD_C" ]; then
    temp_color="$TEMP_COLOR_COLD"
else
    temp_color="$TEMP_COLOR_NORMAL"
fi

# ------------------------------------------------------------- OUTPUT -------
if [ "$cpu_pct" -ge "$gpu_pct" ]; then
    source="cpu"
    value="$cpu_pct"
    icon="$ICON_CPU"
else
    source="gpu"
    value="$gpu_pct"
    icon="$ICON_GPU"
fi

# Машиночитаемый режим для оверлея Quickshell (см.
# ~/.config/quickshell/desktop/sysinfooverlay/SysinfoOverlay.qml). Тот показывает раскрытую
# таблетку поверх полноэкранных приложений.
if [ "${1:-}" = "--fields" ]; then
    printf '{"mode":"%s","cpu":%s,"gpu":%s,"mem":%s,"mem_used":"%s","mem_total":"%s","temp":"%s","temp_color":"%s","source":"%s"}\n' \
        "$mode" "$cpu_pct" "$gpu_pct" "$mem_pct" "$mem_used" "$mem_total_gib" \
        "$temp" "$temp_color" "$source"
    exit 0
fi

if [ "$mode" = "full" ]; then
    text="$ICON_CPU ${cpu_pct}%   $ICON_GPU ${gpu_pct}%   $ICON_MEM ${mem_pct}%   <span foreground=\"$temp_color\">$ICON_TEMP ${temp}°C</span>"
    class="full-$source"
    toggle_hint="ЛКМ / Super+Home — свернуть"
else
    text="$icon ${value}%"
    class="compact-$source"
    toggle_hint="ЛКМ / Super+Home — полная информация"
fi

tooltip="CPU  ${cpu_pct}%
GPU  ${gpu_pct}%  (${gpu_t}°C)
RAM  ${mem_pct}%  (${mem_used} / ${mem_total_gib} GiB)
TEMP ${temp}°C

${toggle_hint}
ПКМ — ночной режим"

jq -cn \
    --arg text "$text" \
    --arg tooltip "$tooltip" \
    --arg class "$class" \
    '{text: $text, tooltip: $tooltip, class: $class}'

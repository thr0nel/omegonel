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
ICON_CPU="󰘚"
ICON_GPU="󰾲"
ICON_MEM="󰍛"
ICON_TEMP=""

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
GPU_TEMP_CACHE="$STATE_DIR/gpu_temp"
GPU_TTL=5   # секунд: waybar дергает скрипт раз в 2 с, GPU — раз в 5 с

# Кэш хранит «эпоха + значение». EPOCHSECONDS — встроенная переменная bash,
# поэтому date/stat больше не запускаются на каждом обновлении.
now=${EPOCHSECONDS:-$(date +%s)}
gpu_pct=""
if [ -f "$GPU_CACHE" ]; then
    { read -r c_epoch; read -r c_val; } < "$GPU_CACHE" 2>/dev/null || true
    if [[ "${c_epoch:-}" =~ ^[0-9]+$ && "${c_val:-}" =~ ^[0-9]+$ ]] \
        && [ $((now - c_epoch)) -lt "$GPU_TTL" ]; then
        gpu_pct="$c_val"
    fi
fi
if [ -z "$gpu_pct" ]; then
    gpu_pct="$(gpu_busy 2>/dev/null || true)"
    [ -n "$gpu_pct" ] && printf '%s\n%s\n' "$now" "$gpu_pct" > "$GPU_CACHE"
fi
[ -n "$gpu_pct" ] || gpu_pct=0

# ---------------------------------------------------------------- RAM -------
# Читаем /proc/meminfo встроенным read: без awk и без лишних процессов.
mem_total=0
mem_avail=0
while read -r key val _; do
    case "$key" in
        MemTotal:) mem_total=$val ;;
        MemAvailable:)
            mem_avail=$val
            [ "$mem_total" -gt 0 ] && break
            ;;
    esac
done < /proc/meminfo
mem_pct=$(((100 * (mem_total - mem_avail) + mem_total / 2) / mem_total))
# Один знак после запятой — целочисленной арифметикой, без awk.
mem_used_t10=$(((mem_total - mem_avail) * 10 / 1024))
mem_total_t10=$((mem_total * 10 / 1048576))
mem_used="$(printf '%d.%d' $((mem_used_t10 / 10)) $((mem_used_t10 % 10)))"
mem_total_gib="$(printf '%d.%d' $((mem_total_t10 / 10)) $((mem_total_t10 % 10)))"

# ---------------------------------------------------------- TEMPERATURE -----
# Основной источник на SDM845 (kupfer) — hwmon-сенсоры ядер/кластеров
# (cpu0_thermal..cpu7_thermal, cluster0_thermal, cluster1_thermal).
# Берём максимум по CPU-зонам. На десктопе (k10temp/coretemp/zenpower) —
# первый подходящий сенсор, как и раньше.
temp=""
temp_raw=""
for hw in /sys/class/hwmon/hwmon*; do
    [ -e "$hw" ] || continue
    hw_name=""
    read -r hw_name < "$hw/name" 2>/dev/null || continue
    case "$hw_name" in
        k10temp | coretemp | zenpower)
            if [ -r "$hw/temp1_input" ]; then
                t=""
                read -r t < "$hw/temp1_input" 2>/dev/null || t=""
                if [[ "$t" =~ ^-?[0-9]+$ ]]; then
                    temp=$((t / 1000))
                    break
                fi
            fi
            ;;
        cpu[0-9]_thermal | cpu[0-9][0-9]_thermal | cluster[0-9]_thermal)
            if [ -r "$hw/temp1_input" ]; then
                read -r t < "$hw/temp1_input" 2>/dev/null || t=""
                if [[ "$t" =~ ^[0-9]+$ ]] && { [ -z "$temp_raw" ] || [ "$t" -gt "$temp_raw" ]; }; then
                    temp_raw="$t"
                fi
            fi
            ;;
    esac
done
if [ -z "$temp" ] && [ -n "$temp_raw" ]; then
    temp=$((temp_raw / 1000))
fi
# Резерв: /sys/class/thermal — максимум по CPU/кластерным зонам
if [ -z "$temp" ]; then
    for tz in /sys/class/thermal/thermal_zone*; do
        [ -r "$tz/type" ] || continue
        read -r tz_type < "$tz/type" 2>/dev/null || continue
        case "$tz_type" in
            cpu[0-9]*-thermal | cpu[0-9][0-9]*-thermal | cluster[0-9]*-thermal)
                [ -r "$tz/temp" ] || continue
                read -r t < "$tz/temp" 2>/dev/null || t=""
                if [[ "$t" =~ ^[0-9]+$ ]] && { [ -z "$temp_raw" ] || [ "$t" -gt "$temp_raw" ]; }; then
                    temp_raw="$t"
                fi
                ;;
        esac
    done
    if [ -n "$temp_raw" ]; then
        temp=$((temp_raw / 1000))
    fi
fi
# Резервный вариант на случай нестандартного имени сенсора
if [ -z "$temp" ] && [ -r /sys/class/hwmon/hwmon5/temp1_input ]; then
    read -r t < /sys/class/hwmon/hwmon5/temp1_input 2>/dev/null || t=""
    [[ "$t" =~ ^-?[0-9]+$ ]] && temp=$((t / 1000))
fi
[ -n "$temp" ] || temp="--"

# Температура GPU — показываем в подсказке; на AMD берётся из hwmon amdgpu.
# Кэшируем на 5 секунд, как и загрузку GPU.
gpu_t=""
if [ -f "$GPU_TEMP_CACHE" ]; then
    { read -r c_epoch; read -r c_val; } < "$GPU_TEMP_CACHE" 2>/dev/null || true
    if [[ "${c_epoch:-}" =~ ^[0-9]+$ && "${c_val:-}" =~ ^-?[0-9]+$ ]] \
        && [ $((now - c_epoch)) -lt "$GPU_TTL" ]; then
        gpu_t="$c_val"
    fi
fi
if [ -z "$gpu_t" ]; then
    gpu_t="$(gpu_temp 2>/dev/null || true)"
    [ -n "$gpu_t" ] && printf '%s\n%s\n' "$now" "$gpu_t" > "$GPU_TEMP_CACHE"
fi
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

# JSON собираем сами: jq запускался каждый раз (лишний процесс в секунду).
esc_text="${text//\\/\\\\}"
esc_text="${esc_text//\"/\\\"}"
esc_tip="${tooltip//\\/\\\\}"
esc_tip="${esc_tip//\"/\\\"}"
esc_tip="${esc_tip//$'\n'/\\n}"
printf '{"text":"%s","tooltip":"%s","class":"%s"}\n' "$esc_text" "$esc_tip" "$class"

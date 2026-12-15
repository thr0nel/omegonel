#!/usr/bin/env bash
# ============================================================================
#  battery.sh — таблетка батареи для Waybar (ноутбуки)
# ============================================================================
#  На десктопе возвращает пустой JSON с class=empty — CSS скрывает таблетку.
#  На ноутбуке показывает средний заряд (несколько батарей — по ёмкости),
#  иконку, состояние зарядки и время до разряда.
#
#  Формат: Waybar custom module, return-type=json.
# ============================================================================
set -u

esc() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//$'\n'/\\n}"
    s="${s//$'\r'/}"
    s="${s//$'\t'/\\t}"
    printf '%s' "$s"
}

json() {
    printf '{"text":"%s","class":"%s","tooltip":"%s"}\n' \
        "$(esc "$1")" "$(esc "$2")" "$(esc "$3")"
}

bats=()
for b in /sys/class/power_supply/BAT*; do
    [[ -r "$b/capacity" ]] && bats+=("$b")
done

# Телефоны: батарея может называться не BAT* (например bq27411-0).
if (( ${#bats[@]} == 0 )); then
    for b in /sys/class/power_supply/*; do
        [[ -r "$b/capacity" ]] || continue
        bats+=("$b")
    done
fi

if (( ${#bats[@]} == 0 )); then
    printf '{"text":"","class":"empty","tooltip":""}\n'
    exit 0
fi

total_weight=0
total_cap=0
charging=0
full=0
tooltip=""

for b in "${bats[@]}"; do
    name="$(basename "$b")"
    cap="$(cat "$b/capacity" 2>/dev/null || echo 0)"
    [[ "$cap" =~ ^[0-9]+$ ]] || cap=0
    # capacity в sysfs всегда 0..100. Значения вне диапазона (напр. 65535 = 0xFFFF
    # от битого bq27411) — мусор драйвера, не тысячные доли.
    if (( cap > 100 )); then
        # fallback: считать из charge_now/charge_full, иначе 0
        now="$(cat "$b/charge_now" 2>/dev/null || echo 0)"
        full="$(cat "$b/charge_full" 2>/dev/null || echo 0)"
        if [[ "$now" =~ ^[0-9]+$ && "$full" =~ ^[0-9]+$ ]] && (( full > 0 )); then
            cap=$(( now * 100 / full ))
        else
            cap=0
        fi
    fi
    (( cap > 100 )) && cap=100
    (( cap < 0 )) && cap=0
    status="$(cat "$b/status" 2>/dev/null || echo Unknown)"

    weight=1
    for f in energy_full charge_full energy_full_design charge_full_design; do
        if [[ -r "$b/$f" ]]; then
            v="$(cat "$b/$f" 2>/dev/null || echo 0)"
            if [[ "$v" =~ ^[0-9]+$ ]] && (( v > 0 )); then
                weight="$v"
                break
            fi
        fi
    done

    total_weight=$((total_weight + weight))
    total_cap=$((total_cap + cap * weight))

    case "$status" in
        Charging) charging=1 ;;
        Full)     full=1 ;;
    esac

    line="$name: ${cap}% (${status})"
    # Время до разряда: energy_now / power_now (мкВт·ч / мкВт).
    if [[ "$status" == Discharging && -r "$b/power_now" && -r "$b/energy_now" ]]; then
        power="$(cat "$b/power_now" 2>/dev/null || echo 0)"
        energy="$(cat "$b/energy_now" 2>/dev/null || echo 0)"
        if [[ "$power" =~ ^[0-9]+$ && "$energy" =~ ^[0-9]+$ ]] && (( power > 0 )); then
            minutes=$(( energy * 60 / power ))
            line+=$(printf ' — ~%dч %02dм' "$((minutes / 60))" "$((minutes % 60))")
        fi
    fi
    tooltip+="$line"$'\n'
done

if (( total_weight > 0 )); then
    percent=$(( (total_cap + total_weight / 2) / total_weight ))
else
    percent=0
fi
(( percent > 100 )) && percent=100
(( percent < 0 )) && percent=0

# Активная зарядка: смотрим реальный входной ток USB-зарядника, потому что
# статус bq27411 на этом устройстве недостоверен (Full при ~48%).
charging=0
for p in /sys/class/power_supply/*; do
    [[ "$(cat "$p/type" 2>/dev/null)" == "USB" ]] || continue
    [[ "$(cat "$p/online" 2>/dev/null)" == "1" ]] || continue
    cur="$(cat "$p/current_now" 2>/dev/null || echo 0)"
    [[ "$cur" =~ ^[0-9]+$ ]] || cur=0
    (( cur >= 100000 )) && charging=1
done

if (( charging )); then
    icon="󰂅"
    class="charging"
elif (( full )); then
    icon="󰁹"
    class="full"
else
    icon="󰁹"
    if (( percent <= 15 )); then class="low"; else class="battery"; fi
fi

tooltip+=$(printf 'Средний заряд: %d%%' "$percent")
json "$icon $percent%" "$class" "$tooltip"

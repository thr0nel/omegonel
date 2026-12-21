#!/usr/bin/env bash
# ============================================================================
#  kupfer-perf.sh — энергосберегающая настройка телефона (root)
# ============================================================================
#  Идемпотентно и только по существующим файлам sysfs:
#    * CPU: governor schedutil, energy_performance_preference=balance_power;
#    * GPU/шины: devfreq governor simple_ondemand (Adreno kgsl и др.);
#    * выводит только реально изменённые параметры.
#  Ставится в /usr/local/bin/kupfer-perf.sh и запускается при загрузке
#  юнитом kupfer-perf.service; вручную — `omegonel perf` (через sudo).
# ============================================================================
set -uo pipefail

log() { printf 'kupfer-perf: %s\n' "$*"; }

write_if_diff() {
    local file="$1" value="$2" cur
    [[ -w "$file" ]] || return 0
    cur="$(cat "$file" 2>/dev/null || true)"
    [[ "$cur" == "$value" ]] && return 0
    if printf '%s\n' "$value" >"$file" 2>/dev/null; then
        log "$file <- $value"
    fi
    return 0
}

# ---------------------------------------------------------------------------
# CPU: schedutil + энергоэффективный EPP
# ---------------------------------------------------------------------------
shopt -s nullglob
for policy in /sys/devices/system/cpu/cpufreq/policy*; do
    [[ -d "$policy" ]] || continue

    if [[ -r "$policy/scaling_available_governors" ]] && \
       grep -qw schedutil "$policy/scaling_available_governors"; then
        write_if_diff "$policy/scaling_governor" schedutil
    fi

    # Ядро может отдавать EPP на уровне policy или отдельного CPU.
    for epp in "$policy/energy_performance_preference" \
               /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference; do
        [[ -e "$epp" ]] || continue
        avail="${epp%/*}/energy_performance_available_preferences"
        if [[ -r "$avail" ]] && grep -qw balance_power "$avail"; then
            write_if_diff "$epp" balance_power
        fi
    done
done

# ---------------------------------------------------------------------------
# GPU и interconnect: simple_ondemand, если поддерживается
# ---------------------------------------------------------------------------
for df in /sys/class/devfreq/* /sys/class/kgsl/kgsl-3d0/devfreq; do
    [[ -d "$df" ]] || continue
    gov="$df/governor"
    avail="$df/available_governors"
    [[ -w "$gov" && -r "$avail" ]] || continue
    if grep -qw simple_ondemand "$avail"; then
        write_if_diff "$gov" simple_ondemand
    fi
done

exit 0
